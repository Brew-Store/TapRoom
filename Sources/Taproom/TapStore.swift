// TapStore.swift
//
// Taproom v1.0.0 — project persistence under Documents/Taproom/.
// Foundation only, host-testable (base directory is injectable).
//
// The BrewStore lesson, applied from day one: decoding is
// per-record and non-destructive. A record Taproom cannot decode
// is kept verbatim, shown as damaged, and written back on every
// save — never silently dropped, never rewritten to an empty
// list. Only the author deleting it removes it.

import Foundation

/// A stored record that could not be decoded, kept verbatim.
struct TapDamagedRecord: Identifiable, Equatable, Sendable {
    var id: String
    /// The raw JSON object text, exactly as stored.
    var rawJSON: String
    /// Plain reason it could not be read.
    var reason: String
}

struct TapStoreContents: Equatable, Sendable {
    var projects: [TapProject] = []
    var damaged: [TapDamagedRecord] = []
}

final class TapStore {
    let baseURL: URL
    /// Serialises saves: v1.0.6 saves run off the main thread
    /// (debounced) and can race a synchronous flush.
    private let saveLock = NSLock()
    /// Highest save generation written so far. A debounced
    /// off-main save carrying an older snapshot must never
    /// overwrite a newer flush that landed first.
    private var lastWrittenGeneration: Int64 = 0

    var projectsFileURL: URL { baseURL.appendingPathComponent("projects.json") }
    var iconsURL: URL { baseURL.appendingPathComponent("Icons", isDirectory: true) }

    /// Default store: Documents/TapRoom/. v1.0.2 renamed the app
    /// Taproom -> TapRoom (capital R); a store folder left by an
    /// older build is renamed in place so projects carry over.
    convenience init() {
        let documents = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.init(baseURL: TapStore.migratedBaseURL(documents: documents))
    }

    /// Documents/TapRoom, renaming a pre-rename Documents/Taproom
    /// folder if one is there. iOS volumes are usually
    /// case-insensitive, so the old folder is found by listing
    /// Documents (a path lookup for "TapRoom" would match it) and
    /// renamed via a temporary name. Any failure leaves the old
    /// folder in use rather than starting empty.
    static func migratedBaseURL(documents: URL) -> URL {
        let fm = FileManager.default
        let target = documents.appendingPathComponent("TapRoom", isDirectory: true)
        let entries = (try? fm.contentsOfDirectory(atPath: documents.path)) ?? []
        guard let existing = entries.first(where: {
            $0.lowercased() == "taproom"
        }) else { return target }
        if existing == "TapRoom" { return target }
        let old = documents.appendingPathComponent(existing, isDirectory: true)
        let temp = documents.appendingPathComponent(
            ".TapRoom-rename-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.moveItem(at: old, to: temp)
            try fm.moveItem(at: temp, to: target)
            return target
        } catch {
            // Best effort: put it back / keep using wherever it is.
            if fm.fileExists(atPath: temp.path),
               !fm.fileExists(atPath: old.path) {
                try? fm.moveItem(at: temp, to: old)
            }
            return fm.fileExists(atPath: target.path) ? target : old
        }
    }

    init(baseURL: URL) {
        self.baseURL = baseURL
    }

    func ensureDirectories() {
        try? FileManager.default.createDirectory(
            at: iconsURL, withIntermediateDirectories: true)
    }

    // MARK: - Load / save

    /// Load every project. A missing file is an empty store; a
    /// file that is not a JSON array at all is reported as one
    /// damaged record holding the whole text, so a save can never
    /// quietly replace it with [].
    func load() -> TapStoreContents {
        ensureDirectories()
        guard let data = try? Data(contentsOf: projectsFileURL) else {
            return TapStoreContents()
        }
        // v1.0.6: one decode pass. The old load parsed the whole
        // file with JSONSerialization, re-serialised every
        // record, then JSONDecoder-decoded each one — a 300-app
        // project paid for its JSON three times at launch.
        // TapStoreRecord isolates per-record failure the same
        // way: a record that cannot decode is captured verbatim
        // as damaged, never dropped.
        guard let records = try? JSONDecoder().decode(
            [TapStoreRecord].self, from: data) else {
            let raw = String(data: data, encoding: .utf8) ?? ""
            return TapStoreContents(projects: [], damaged: [
                TapDamagedRecord(
                    id: "whole-file",
                    rawJSON: raw,
                    reason: "projects.json is not a list of projects, so TapRoom could not read any of it. The file is kept exactly as it is."),
            ])
        }
        var contents = TapStoreContents()
        for (index, record) in records.enumerated() {
            switch record {
            case .project(let project):
                contents.projects.append(project)
            case .damaged(let value, let errorText):
                if case .object(let object) = value {
                    contents.damaged.append(TapDamagedRecord(
                        id: objectID(object) ?? "record-\(index)",
                        rawJSON: rawText(of: value),
                        reason: "This project could not be read (\(errorText)). It is kept exactly as stored."))
                } else {
                    contents.damaged.append(TapDamagedRecord(
                        id: "record-\(index)",
                        rawJSON: rawText(of: value),
                        reason: "This entry is not a project object. It is kept exactly as stored."))
                }
            }
        }
        return contents
    }

    private func objectID(_ object: [String: TapJSONValue]) -> String? {
        if case .string(let id) = object["id"] { return id }
        return nil
    }

    private func rawText(of value: TapJSONValue) -> String {
        if case .string(let text) = value { return text }
        if let data = try? JSONSerialization.data(
            withJSONObject: value.anyValue),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return "\(value.anyValue)"
    }

    /// Save projects + damaged records. Damaged records are
    /// written back verbatim (valid JSON objects byte-for-byte;
    /// anything else as a JSON string record rather than being
    /// dropped; the whole-file record blocks the save rather
    /// than being destroyed).
    /// Returns a plain error message, or nil on success.
    ///
    /// v1.0.6: single-pass. The old save encoded every project,
    /// parsed each back into objects, then pretty-printed the
    /// whole file with sorted keys — three full serialisations
    /// of a 300-app project, synchronously on the main thread,
    /// ~2 s on host. Now each project is encoded once and the
    /// fragments are joined; the file is compact JSON (same
    /// document, load is unchanged). `generation` guards
    /// ordering when a debounced background save races a flush:
    /// a stale generation is dropped, never written over newer
    /// data. Generation 0 (the default) always writes, for
    /// callers that do not sequence saves.
    @discardableResult
    func save(_ contents: TapStoreContents, generation: Int64 = 0) -> String? {
        saveLock.lock(); defer { saveLock.unlock() }
        if generation != 0, generation < lastWrittenGeneration {
            return nil  // a newer save already landed; drop stale
        }
        ensureDirectories()
        if contents.damaged.contains(where: { $0.id == "whole-file" }) {
            return "projects.json could not be read at all, so TapRoom will not overwrite it. Fix or move the file in Files (On My iPhone → TapRoom), then reopen TapRoom."
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var fragments: [Data] = []
        fragments.reserveCapacity(contents.projects.count + contents.damaged.count)
        for project in contents.projects {
            guard let data = try? encoder.encode(project) else {
                return "A project could not be written. Nothing was saved."
            }
            fragments.append(data)
        }
        for damaged in contents.damaged {
            if let data = damaged.rawJSON.data(using: .utf8),
               (try? JSONSerialization.jsonObject(with: data)) is [String: Any] {
                // Verbatim: the exact bytes that were stored.
                fragments.append(data)
            } else if let data = try? encoder.encode(damaged.rawJSON) {
                // Not a JSON object: keep it as a string record
                // rather than dropping it. It stays damaged and
                // visible.
                fragments.append(data)
            } else {
                return "Projects could not be written. Nothing was saved."
            }
        }
        var data = Data("[".utf8)
        for (index, fragment) in fragments.enumerated() {
            if index > 0 { data.append(Data(",".utf8)) }
            data.append(fragment)
        }
        data.append(Data("]\n".utf8))
        do {
            try data.write(to: projectsFileURL, options: .atomic)
            if generation != 0 { lastWrittenGeneration = generation }
            return nil
        } catch {
            return "Projects could not be saved: \(error.localizedDescription)"
        }
    }

    // MARK: - Icons

    /// Store icon PNG bytes; returns the file name to keep on the
    /// project/app/tweak, or nil when the write failed.
    func saveIcon(_ png: Data) -> String? {
        ensureDirectories()
        let name = "\(UUID().uuidString).png"
        let url = iconsURL.appendingPathComponent(name)
        guard (try? png.write(to: url, options: .atomic)) != nil else { return nil }
        return name
    }

    func iconData(fileName: String) -> Data? {
        // File names are Taproom-generated UUIDs; refuse anything
        // that tries to leave the Icons folder.
        guard !fileName.contains("/"), !fileName.contains("..") else { return nil }
        return try? Data(contentsOf: iconsURL.appendingPathComponent(fileName))
    }

    func deleteIcon(fileName: String) {
        guard !fileName.contains("/"), !fileName.contains("..") else { return }
        try? FileManager.default.removeItem(
            at: iconsURL.appendingPathComponent(fileName))
    }
}

// v1.0.6: saves run off the main thread. save() is serialised
// by saveLock and generation-guarded; icon file reads/writes
// are independent file operations. Safe to share across tasks.
extension TapStore: @unchecked Sendable {}

/// One stored record: a decoded project, or the verbatim value
/// plus why it could not decode. Decoding never throws, so one
/// damaged record cannot fail the whole file.
private enum TapStoreRecord: Decodable {
    case project(TapProject)
    case damaged(TapJSONValue, String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        do {
            self = .project(try container.decode(TapProject.self))
        } catch {
            let value = (try? container.decode(TapJSONValue.self)) ?? .null
            self = .damaged(value, error.localizedDescription)
        }
    }
}
