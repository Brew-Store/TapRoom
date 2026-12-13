// TapIPA.swift
//
// Taproom v1.0.0 — read name / bundle ID / version / minimum iOS /
// icon out of a picked .ipa or .tipa, so adding an app fills
// itself in. Foundation only, host-testable.
//
// Adapted from BrewStore's BruIpaInfo fast random-access reader
// (same owner, GPL-3.0): tail + central directory + Info.plist +
// one icon entry, never the whole file — a 500 MB .ipa costs a
// few hundred KiB of reads. Any fast-path failure falls back to
// a whole-file ZipArchive parse. Icons that live only in
// Assets.car are NOT decoded (no .car decoder); that case is
// reported plainly so the author knows to supply an icon.

import Foundation

struct TapIPAInfo: Equatable {
    var fileName: String
    var displayName: String
    var bundleID: String
    var version: String
    var minimumOSVersion: String
    var sizeBytes: Int64
    var iconPNG: Data?
    /// Plain note when something could not be read, e.g. the icon
    /// lives only in Assets.car. Nil when everything read cleanly.
    var note: String?
}

enum TapIPA {

    static func read(from ipaURL: URL) -> TapIPAInfo {
        let size = fileSizeBytes(ipaURL)
        if let fast = fastRead(from: ipaURL, sizeBytes: size) {
            return fast
        }
        var info = TapIPAInfo(
            fileName: ipaURL.lastPathComponent,
            displayName: ipaURL.deletingPathExtension().lastPathComponent,
            bundleID: "", version: "", minimumOSVersion: "",
            sizeBytes: size, iconPNG: nil,
            note: "TapRoom could not read this file as an .ipa/.tipa, so nothing was filled in. Check the file, or add the app manually.")
        guard let data = try? Data(contentsOf: ipaURL),
              let entries = try? ZipArchive.parse(zipData: data, limits: .ipa),
              let plistEntry = entries.first(where: { $0.path.hasSuffix(".app/Info.plist") }),
              let plistData = try? ZipArchive.decode(
                plistEntry, maxFileBytes: ZipArchive.ZipLimits.ipa.perFile),
              let plist = try? PropertyListSerialization.propertyList(
                from: plistData, format: nil) as? [String: Any] else {
            return info
        }
        applyPlist(plist, to: &info)
        let appPrefix = String(plistEntry.path.dropLast("/Info.plist".count))
        let paths = entries.map { $0.path }
        if let iconPath = pickIconPath(appPrefix: appPrefix, appPaths: paths,
                                       plistIconFiles: plistIconFiles(from: plist)),
           let entry = entries.first(where: { $0.path == iconPath }),
           let bytes = try? ZipArchive.decode(
            entry, maxFileBytes: ZipArchive.ZipLimits.ipa.perFile) {
            info.iconPNG = bytes
            info.note = nil
        } else {
            info.note = iconMissingNote(appPrefix: appPrefix, appPaths: paths)
        }
        return info
    }

    // MARK: - Plist fields

    private static func applyPlist(_ plist: [String: Any], to info: inout TapIPAInfo) {
        if let name = plist["CFBundleDisplayName"] as? String, !name.isEmpty {
            info.displayName = name
        } else if let name = plist["CFBundleName"] as? String, !name.isEmpty {
            info.displayName = name
        }
        info.bundleID = (plist["CFBundleIdentifier"] as? String) ?? ""
        info.version = (plist["CFBundleShortVersionString"] as? String) ?? ""
        info.minimumOSVersion = (plist["MinimumOSVersion"] as? String) ?? ""
    }

    private static func plistIconFiles(from plist: [String: Any]) -> [String] {
        if let names = plist["CFBundleIconFiles"] as? [String] { return names }
        if let primary = plist["CFBundlePrimaryIcon"] as? [String: Any],
           let names = primary["CFBundleIconFiles"] as? [String] { return names }
        if let icons = plist["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let names = primary["CFBundleIconFiles"] as? [String] { return names }
        return []
    }

    /// Preferred icon path inside the .app (BrewStore's order):
    /// CFBundleIconFiles names (@2x, @3x, plain), then
    /// AppIcon60x60 variants, then any other AppIcon*.png.
    static func pickIconPath(appPrefix: String, appPaths: [String],
                             plistIconFiles: [String]) -> String? {
        let inApp = appPaths.filter { $0.hasPrefix(appPrefix + "/") }
        func find(_ fileName: String) -> String? {
            let suffix = "/" + fileName
            return inApp.first(where: { $0.hasSuffix(suffix) })
        }
        for base in plistIconFiles {
            let stem = base.hasSuffix(".png") ? String(base.dropLast(4)) : base
            for suffix in ["@2x.png", "@3x.png", ".png"] {
                if let hit = find(stem + suffix) { return hit }
            }
        }
        for want in ["AppIcon60x60@2x.png", "AppIcon60x60@3x.png", "AppIcon60x60.png"] {
            if let hit = find(want) { return hit }
        }
        let others = inApp.filter {
            $0.hasSuffix(".png")
                && $0.split(separator: "/").last.map({ $0.hasPrefix("AppIcon") }) == true
        }
        return others.sorted {
            iconRank($0) < iconRank($1)
                || (iconRank($0) == iconRank($1) && $0 < $1)
        }.first
    }

    private static func iconRank(_ path: String) -> Int {
        if path.contains("@2x") { return 0 }
        if path.contains("@3x") { return 1 }
        return 2
    }

    private static func iconMissingNote(appPrefix: String, appPaths: [String]) -> String {
        let hasCar = appPaths.contains {
            $0.hasPrefix(appPrefix + "/") && $0.hasSuffix("Assets.car")
        }
        if hasCar {
            return "This app's icon lives only in Assets.car, which TapRoom cannot unpack. Pick an icon image or paste an icon URL — otherwise BrewStore shows a letter tile."
        }
        return "No icon PNG was found inside this app. Pick an icon image or paste an icon URL — otherwise BrewStore shows a letter tile."
    }

    private static func fileSizeBytes(_ url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    // MARK: - Fast random-access reader (adapted from BrewStore)

    private struct FastEntry {
        let path: String
        let method: Int
        let crc: UInt32
        let compSize: Int
        let uncompSize: Int
        let localOffset: Int
    }

    private static func fastRead(from ipaURL: URL, sizeBytes: Int64) -> TapIPAInfo? {
        guard let handle = try? FileHandle(forReadingFrom: ipaURL),
              let fileSize = handleFileSize(handle),
              let entries = centralEntries(handle: handle, fileSize: fileSize),
              let plistEntry = entries.first(where: { $0.path.hasSuffix(".app/Info.plist") }),
              let plistData = entryData(handle: handle, entry: plistEntry,
                                        fileSize: fileSize),
              let plist = try? PropertyListSerialization.propertyList(
                from: plistData, format: nil) as? [String: Any] else { return nil }
        var info = TapIPAInfo(
            fileName: ipaURL.lastPathComponent,
            displayName: ipaURL.deletingPathExtension().lastPathComponent,
            bundleID: "", version: "", minimumOSVersion: "",
            sizeBytes: sizeBytes, iconPNG: nil, note: nil)
        applyPlist(plist, to: &info)
        let appPrefix = String(plistEntry.path.dropLast("/Info.plist".count))
        let paths = entries.map { $0.path }
        if let iconPath = pickIconPath(appPrefix: appPrefix, appPaths: paths,
                                       plistIconFiles: plistIconFiles(from: plist)),
           let iconEntry = entries.first(where: { $0.path == iconPath }),
           let bytes = entryData(handle: handle, entry: iconEntry, fileSize: fileSize) {
            info.iconPNG = bytes
        } else {
            info.note = iconMissingNote(appPrefix: appPrefix, appPaths: paths)
        }
        return info
    }

    private static func handleFileSize(_ handle: FileHandle) -> UInt64? {
        // Legacy non-throwing seek API on both toolchains (the
        // modern seek(toOffset:) throws on iOS but not Linux).
        let end = handle.seekToEndOfFile()
        handle.seek(toFileOffset: 0)
        return end
    }

    private static func readAt(handle: FileHandle, offset: UInt64,
                               length: Int) -> Data? {
        guard length >= 0 else { return nil }
        if length == 0 { return Data() }
        handle.seek(toFileOffset: offset)
        let data = handle.readData(ofLength: length)
        guard data.count == length else { return nil }
        return data
    }

    private static func centralEntries(handle: FileHandle,
                                       fileSize: UInt64) -> [FastEntry]? {
        guard fileSize >= 22 else { return nil }
        let tailSize = min(fileSize, 65_557)
        guard let tail = readAt(handle: handle, offset: fileSize - tailSize,
                                length: Int(tailSize)) else { return nil }
        var eocd = -1
        var i = tail.count - 22
        while i >= 0 {
            if ZipArchive.u32(tail, i) == 0x06054B50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { return nil }
        let eocdOffset = fileSize - tailSize + UInt64(eocd)
        var totalEntries = UInt64(ZipArchive.u16(tail, eocd + 10))
        var cdSize = UInt64(ZipArchive.u32(tail, eocd + 12))
        var cdOffset = UInt64(ZipArchive.u32(tail, eocd + 16))
        if totalEntries == 0xFFFF || cdSize == 0xFFFF_FFFF || cdOffset == 0xFFFF_FFFF {
            guard eocdOffset >= 20,
                  let locator = readAt(handle: handle, offset: eocdOffset - 20,
                                       length: 20),
                  ZipArchive.u32(locator, 0) == 0x07064B50 else { return nil }
            let zip64Offset = ZipArchive.u64(locator, 8)
            guard let rec = readAt(handle: handle, offset: zip64Offset, length: 56),
                  ZipArchive.u32(rec, 0) == 0x06064B50 else { return nil }
            totalEntries = ZipArchive.u64(rec, 32)
            cdSize = ZipArchive.u64(rec, 40)
            cdOffset = ZipArchive.u64(rec, 48)
        }
        guard totalEntries > 0, totalEntries <= UInt64(Int.max),
              cdSize <= UInt64(Int.max), cdOffset <= UInt64(Int.max),
              cdOffset + cdSize <= fileSize else { return nil }
        guard let cd = readAt(handle: handle, offset: cdOffset,
                              length: Int(cdSize)) else { return nil }

        var entries: [FastEntry] = []
        var p = 0
        for _ in 0..<Int(totalEntries) {
            guard p + 46 <= cd.count, ZipArchive.u32(cd, p) == 0x02014B50 else {
                return nil
            }
            let flags = ZipArchive.u16(cd, p + 8)
            let method = ZipArchive.u16(cd, p + 10)
            let crc = ZipArchive.u32(cd, p + 16)
            var compSize = Int(ZipArchive.u32(cd, p + 20))
            var uncompSize = Int(ZipArchive.u32(cd, p + 24))
            let nameLen = ZipArchive.u16(cd, p + 28)
            let extraLen = ZipArchive.u16(cd, p + 30)
            let commentLen = ZipArchive.u16(cd, p + 32)
            var localOffset = Int(ZipArchive.u32(cd, p + 42))
            guard p + 46 + nameLen + extraLen + commentLen <= cd.count else {
                return nil
            }
            let nameData = cd.subdata(in: (p + 46)..<(p + 46 + nameLen))
            if compSize == 0xFFFF_FFFF || uncompSize == 0xFFFF_FFFF
                || localOffset == 0xFFFF_FFFF {
                var ep = p + 46 + nameLen
                let extraEnd = ep + extraLen
                while ep + 4 <= extraEnd {
                    let tag = ZipArchive.u16(cd, ep)
                    let size = ZipArchive.u16(cd, ep + 2)
                    if tag == 0x0001 {
                        var q = ep + 4
                        if uncompSize == 0xFFFF_FFFF {
                            uncompSize = Int(ZipArchive.u64(cd, q)); q += 8
                        }
                        if compSize == 0xFFFF_FFFF {
                            compSize = Int(ZipArchive.u64(cd, q)); q += 8
                        }
                        if localOffset == 0xFFFF_FFFF {
                            localOffset = Int(ZipArchive.u64(cd, q)); q += 8
                        }
                        break
                    }
                    ep += 4 + size
                }
            }
            p += 46 + nameLen + extraLen + commentLen
            guard compSize >= 0, uncompSize >= 0, localOffset >= 0 else { return nil }
            guard let rawName = String(data: nameData, encoding: .utf8) else { continue }
            if rawName.hasSuffix("/") { continue }
            guard let path = ZipArchive.safePath(rawName) else { continue }
            guard (flags & 0x01) == 0 else { return nil } // encrypted
            guard method == 0 || method == 8 else { continue }
            entries.append(FastEntry(path: path, method: method, crc: crc,
                                     compSize: compSize, uncompSize: uncompSize,
                                     localOffset: localOffset))
        }
        return entries
    }

    private static func entryData(handle: FileHandle, entry: FastEntry,
                                  fileSize: UInt64) -> Data? {
        guard entry.uncompSize <= ZipArchive.ZipLimits.ipa.perFile,
              entry.localOffset >= 0,
              UInt64(entry.localOffset) + 30 <= fileSize else { return nil }
        guard let header = readAt(handle: handle,
                                  offset: UInt64(entry.localOffset),
                                  length: 30),
              ZipArchive.u32(header, 0) == 0x04034B50 else { return nil }
        let nameLen = ZipArchive.u16(header, 26)
        let extraLen = ZipArchive.u16(header, 28)
        let dataStart = UInt64(entry.localOffset) + 30
            + UInt64(nameLen) + UInt64(extraLen)
        guard dataStart + UInt64(entry.compSize) <= fileSize else { return nil }
        guard let compressed = readAt(handle: handle, offset: dataStart,
                                      length: entry.compSize) else { return nil }
        let data: Data
        switch entry.method {
        case 0:
            data = compressed
        case 8:
            guard let inflated = ZipInflate.inflateRaw(
                    compressed, expectedSize: entry.uncompSize,
                    maxFileBytes: ZipArchive.ZipLimits.ipa.perFile)
                    ?? ZipInflate.inflateZlib(
                        compressed, expectedSize: entry.uncompSize,
                        maxFileBytes: ZipArchive.ZipLimits.ipa.perFile)
            else { return nil }
            data = inflated
        default:
            return nil
        }
        guard data.count == entry.uncompSize,
              ZipArchive.crc32(data) == entry.crc else { return nil }
        return data
    }
}
