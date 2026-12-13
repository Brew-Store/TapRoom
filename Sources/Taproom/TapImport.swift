// TapImport.swift
//
// Taproom v1.0.0 — import an existing source document into an
// editable project. Foundation only, host-testable.
//
// Reads the families BrewStore reads as JSON: BrewStore native
// (bruStoreVersion), AltStore-family (apps array), and the ESign
// top-level array form. Field resolution mirrors BrewStore's
// parser (localizedDescription first, versions[0] merge,
// screenshot shapes, patreon object) so what Taproom shows is
// what BrewStore showed.
//
// Unknown keys are preserved (TapJSONValue) and re-emitted on
// export. What genuinely cannot be carried over is reported in
// plain notes: screenshot dimensions, grouped screenshot layout,
// and anything Taproom had to flatten.

import Foundation

enum TapImport {

    struct Result: Sendable {
        var project: TapProject
        var notes: [String]
        /// "BrewStore", "AltStore-family", or "ESign (app list)".
        var formatName: String
    }

    /// Parse a fetched source document. Nil when the document is
    /// not a source Taproom understands (not JSON, or JSON with no
    /// apps array) — the caller shows a plain message.
    static func parse(data: Data, sourceURL: String) -> Result? {
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        if let root = json as? [String: Any] {
            let isNative = root["bruStoreVersion"] != nil
            guard root["apps"] is [[String: Any]] || isNative else { return nil }
            return parseRoot(root, sourceURL: sourceURL,
                             formatName: isNative ? "BrewStore" : "AltStore-family")
        }
        if let rawApps = json as? [[String: Any]] {
            var notes: [String] = []
            var project = TapProject()
            project.title = titleFromURL(sourceURL)
            project.identifier = TapProject.suggestedIdentifier(forTitle: project.title)
            project.publishedURL = sourceURL
            project.apps = rawApps.map { importApp($0, notes: &notes) }
            notes.append("This source is a bare app list (ESign form) with no source name or icon — TapRoom filled those in from the URL; edit them before publishing.")
            return Result(project: project, notes: notes,
                          formatName: "ESign (app list)")
        }
        return nil
    }

    // MARK: - Root

    private static let knownRootKeys: Set<String> = [
        "bruStoreVersion", "name", "identifier", "subtitle", "description",
        "iconURL", "website", "tintColor", "apps", "tweaks", "patreonURL",
    ]

    private static func parseRoot(_ root: [String: Any], sourceURL: String,
                                  formatName: String) -> Result {
        var notes: [String] = []
        var project = TapProject()
        project.title = string(root["name"]) ?? titleFromURL(sourceURL)
        project.subtitle = string(root["subtitle"]) ?? ""
        project.projectDescription = string(root["description"]) ?? ""
        project.iconURL = string(root["iconURL"]) ?? ""
        project.identifier = string(root["identifier"])
            ?? TapProject.suggestedIdentifier(forTitle: project.title)
        project.websiteURL = string(root["website"]) ?? ""
        project.tintColorHex = string(root["tintColor"]) ?? ""
        project.publishedURL = sourceURL
        if let (owner, repo) = gitHubOwnerRepo(fromRawURL: sourceURL) {
            project.gitHubOwner = owner
            project.gitHubRepo = repo
        }
        // Source-level patreonURL is the fallback campaign link in
        // the AltStore family; per-app values win. Apps that rely
        // on the fallback get it copied in, so the exported source
        // is explicit per app.
        let patreonFallback = string(root["patreonURL"]) ?? ""
        if let rawApps = root["apps"] as? [[String: Any]] {
            project.apps = rawApps.map {
                importApp($0, patreonFallback: patreonFallback, notes: &notes)
            }
        }
        if let rawTweaks = root["tweaks"] as? [[String: Any]] {
            project.tweaks = rawTweaks.map { importTweak($0) }
        }
        var extra: [String: TapJSONValue] = [:]
        for (key, value) in root where !knownRootKeys.contains(key) {
            extra[key] = TapJSONValue(any: value)
        }
        project.extraRootFields = extra
        if !extra.isEmpty {
            notes.append("Source fields TapRoom does not edit (\(extra.keys.sorted().joined(separator: ", "))) are kept as-is and written back when you export or publish.")
        }
        return Result(project: project, notes: notes, formatName: formatName)
    }

    // MARK: - Apps

    private static let knownAppKeys: Set<String> = [
        "name", "bundleID", "bundleIdentifier", "developerName", "dev",
        "subtitle", "version", "versionDate", "versionDescription",
        "description", "localizedDescription", "downloadURL", "down",
        "iconURL", "icon", "screenshots", "screenshotURLs", "screenshotUrls",
        "ipadScreenshotUrls", "ipadScreenshotURLs", "iphoneScreenshotUrls",
        "iphoneScreenshotURLs", "screenshotsURL", "screenshot",
        "category", "Section", "categories", "genre", "size",
        "minimumOSVersion", "minOSVersion", "minimumOsVersion", "minimumIOSVersion",
        "price", "currency", "paymentType", "paymentURL", "patreonURL",
        "paymentVerificationURL", "patreon", "versions",
    ]

    private static func importApp(_ raw: [String: Any],
                                  patreonFallback: String = "",
                                  notes: inout [String]) -> TapApp {
        var dict = raw
        // versions[0] is the current release (AltStore form); it
        // wins for the versioned fields, mirroring BrewStore.
        let versions = raw["versions"] as? [[String: Any]] ?? []
        let latest = versions.first
        if let latest {
            for key in ["version", "versionDate", "versionDescription",
                        "downloadURL", "size", "minOSVersion",
                        "minimumOSVersion", "minimumOsVersion",
                        "minimumIOSVersion"] {
                if let value = latest[key] { dict[key] = value }
            }
            if latest["versionDate"] == nil, let date = latest["date"] {
                dict["versionDate"] = date
            }
        }
        var app = TapApp()
        app.bundleID = string(dict["bundleID"])
            ?? string(dict["bundleIdentifier"])
            ?? string(dict["identifier"]) ?? ""
        app.name = string(dict["name"]) ?? app.bundleID
        app.developerName = string(dict["developerName"]) ?? string(dict["dev"]) ?? ""
        app.subtitle = string(dict["subtitle"]) ?? ""
        app.version = string(dict["version"]) ?? ""
        app.versionDate = dateValue(dict["versionDate"])
        app.versionDescription = string(dict["versionDescription"]) ?? ""
        app.appDescription = string(dict["localizedDescription"])
            ?? string(dict["description"])
            ?? latest.flatMap { string($0["localizedDescription"]) ?? string($0["description"]) }
            ?? ""
        app.downloadURL = string(dict["downloadURL"]) ?? string(dict["down"]) ?? ""
        app.iconURL = string(dict["iconURL"]) ?? string(dict["icon"]) ?? ""
        app.screenshots = screenshotURLs(dict, latest: latest, appName: app.name,
                                         notes: &notes)
        app.category = string(dict["category"]) ?? string(dict["Section"])
            ?? firstString(dict["categories"]) ?? string(dict["genre"])
            ?? latest.flatMap {
                string($0["category"]) ?? firstString($0["categories"])
                    ?? string($0["genre"])
            } ?? ""
        app.sizeBytes = intValue(dict["size"])
        app.minimumOSVersion = string(dict["minOSVersion"])
            ?? string(dict["minimumOSVersion"])
            ?? string(dict["minimumOsVersion"])
            ?? string(dict["minimumIOSVersion"]) ?? ""
        // Older version entries are preserved verbatim and written
        // back after the authored latest entry.
        if versions.count > 1 {
            app.olderVersions = versions.dropFirst().map { TapJSONValue(any: $0) }
            notes.append("“\(app.name)” has \(versions.count - 1) older version\(versions.count == 2 ? "" : "s") in its history. TapRoom edits the latest; the older entries are kept and written back unchanged.")
        }
        importPayment(dict, patreonFallback: patreonFallback, into: &app)
        var extra: [String: TapJSONValue] = [:]
        for (key, value) in raw where !knownAppKeys.contains(key) {
            extra[key] = TapJSONValue(any: value)
        }
        app.extraFields = extra
        return app
    }

    private static func importPayment(_ dict: [String: Any],
                                      patreonFallback: String,
                                      into app: inout TapApp) {
        app.price = doubleValue(dict["price"])
        app.currency = string(dict["currency"]) ?? "USD"
        app.paymentURL = string(dict["paymentURL"]) ?? ""
        app.patreonURL = string(dict["patreonURL"]) ?? ""
        app.paymentVerificationURL = string(dict["paymentVerificationURL"]) ?? ""
        if let rawType = string(dict["paymentType"]),
           let kind = TapPaymentKind(rawValue: rawType), kind != .free {
            app.paymentKind = kind
        }
        // AltStore patreon object: pledge / currency / tiers.
        if let patreon = dict["patreon"] as? [String: Any] {
            if let pledge = doubleValue(patreon["pledge"]) {
                app.price = pledge
            }
            if let currency = string(patreon["currency"]) {
                app.currency = currency
            }
            app.patreonTiers = stringArray(patreon["tiers"])
            app.paymentKind = .patreon
        }
        if app.paymentKind == .patreon, app.patreonURL.isEmpty {
            app.patreonURL = patreonFallback
        }
        if app.paymentKind == .free, (app.price ?? 0) > 0 {
            // Price with no route: BrewStore treats it as paid.
            // Keep it visible as a paid app missing its route so
            // validation can say so, rather than silently freeing it.
            app.paymentKind = .url
        }
    }

    // MARK: - Tweaks

    private static let knownTweakKeys: Set<String> = [
        "name", "bundleID", "bundleIdentifier", "identifier", "version",
        "downloadURL", "down", "iconURL", "icon", "description",
        "localizedDescription", "versionDescription", "type", "tweakType",
        "category", "Section", "categories", "genre", "size",
    ]

    private static func importTweak(_ raw: [String: Any]) -> TapTweak {
        var tweak = TapTweak()
        tweak.bundleID = string(raw["bundleID"])
            ?? string(raw["bundleIdentifier"])
            ?? string(raw["identifier"]) ?? ""
        tweak.name = string(raw["name"]) ?? tweak.bundleID
        tweak.version = string(raw["version"]) ?? ""
        tweak.downloadURL = string(raw["downloadURL"]) ?? string(raw["down"]) ?? ""
        tweak.tweakDescription = string(raw["localizedDescription"])
            ?? string(raw["description"])
            ?? string(raw["versionDescription"]) ?? ""
        tweak.type = string(raw["tweakType"]) ?? string(raw["type"]) ?? ""
        tweak.category = string(raw["category"]) ?? string(raw["Section"])
            ?? firstString(raw["categories"]) ?? string(raw["genre"]) ?? ""
        tweak.sizeBytes = intValue(raw["size"])
        tweak.iconURL = string(raw["iconURL"]) ?? string(raw["icon"]) ?? ""
        var extra: [String: TapJSONValue] = [:]
        for (key, value) in raw where !knownTweakKeys.contains(key) {
            extra[key] = TapJSONValue(any: value)
        }
        tweak.extraFields = extra
        return tweak
    }

    // MARK: - Screenshots

    /// Screenshot URLs from any shape BrewStore reads. Dimensions
    /// on Screenshot objects and iPhone/iPad grouping cannot be
    /// represented in the editor; flattening is noted plainly.
    private static func screenshotURLs(_ dict: [String: Any],
                                       latest: [String: Any]?,
                                       appName: String,
                                       notes: inout [String]) -> [String] {
        let keys = ["screenshots", "screenshotURLs", "screenshotUrls",
                    "ipadScreenshotUrls", "ipadScreenshotURLs",
                    "iphoneScreenshotUrls", "iphoneScreenshotURLs",
                    "screenshotsURL", "screenshot"]
        for key in keys {
            let urls = screenshotURLs(forValue: dict[key], appName: appName,
                                      notes: &notes)
            if !urls.isEmpty { return urls }
        }
        if let latest {
            for key in keys {
                let urls = screenshotURLs(forValue: latest[key], appName: appName,
                                          notes: &notes)
                if !urls.isEmpty { return urls }
            }
        }
        return []
    }

    private static func screenshotURLs(forValue value: Any?, appName: String,
                                       notes: inout [String]) -> [String] {
        guard let value else { return [] }
        if let text = value as? String {
            return text.isEmpty ? [] : [text]
        }
        if let items = value as? [Any] {
            var out: [String] = []
            var hadDimensions = false
            for item in items {
                if let text = item as? String, !text.isEmpty {
                    out.append(text)
                } else if let shot = item as? [String: Any],
                          let url = string(shot["imageURL"]) ?? string(shot["url"]) {
                    out.append(url)
                    if shot["width"] != nil || shot["height"] != nil {
                        hadDimensions = true
                    }
                }
            }
            if hadDimensions {
                notes.append("“\(appName)” screenshots carried width/height values; TapRoom keeps the image URLs only, so the sizes won't be written back.")
            }
            return out
        }
        if let grouped = value as? [String: Any] {
            if let url = string(grouped["imageURL"]) ?? string(grouped["url"]) {
                return [url]
            }
            var out: [String] = []
            var groupedNote = false
            for device in ["iphone", "iPhone", "ipad", "iPad"] {
                let urls = screenshotURLs(forValue: grouped[device],
                                          appName: appName, notes: &notes)
                if !urls.isEmpty { groupedNote = true }
                out += urls
            }
            if groupedNote {
                notes.append("“\(appName)” screenshots were split into iPhone/iPad groups; TapRoom keeps one list (iPhone first), so the grouping won't be written back.")
            }
            return out
        }
        return []
    }

    // MARK: - Small helpers

    static func string(_ value: Any?) -> String? {
        if let text = value as? String, !text.isEmpty { return text }
        if let number = value as? NSNumber,
           String(cString: number.objCType) != "c" {
            return number.stringValue
        }
        return nil
    }

    static func intValue(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let text = value as? String { return Int64(text) }
        return nil
    }

    static func doubleValue(_ value: Any?) -> Double? {
        if let number = value as? NSNumber,
           String(cString: number.objCType) != "c" {
            return number.doubleValue
        }
        if let text = value as? String { return Double(text) }
        return nil
    }

    static func dateValue(_ value: Any?) -> Date? {
        if let text = value as? String { return TapDates.parse(text) }
        if let number = value as? NSNumber {
            return Date(timeIntervalSince1970: number.doubleValue)
        }
        return nil
    }

    static func firstString(_ value: Any?) -> String? {
        if let text = value as? String, !text.isEmpty { return text }
        if let items = value as? [Any] {
            for item in items {
                if let text = item as? String, !text.isEmpty { return text }
            }
        }
        return nil
    }

    static func stringArray(_ value: Any?) -> [String] {
        if let text = value as? String, !text.isEmpty { return [text] }
        guard let items = value as? [Any] else { return [] }
        return items.compactMap { item in
            guard let text = item as? String,
                  !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return text
        }
    }

    static func titleFromURL(_ sourceURL: String) -> String {
        guard let url = URL(string: sourceURL), let host = url.host else {
            return "Imported Source"
        }
        return host
    }

    /// owner/repo from a raw.githubusercontent.com URL, so an
    /// imported GitHub-hosted source can republish to the same repo.
    static func gitHubOwnerRepo(fromRawURL sourceURL: String) -> (String, String)? {
        guard let url = URL(string: sourceURL),
              url.host?.lowercased() == "raw.githubusercontent.com" else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        return (parts[0], parts[1])
    }
}
