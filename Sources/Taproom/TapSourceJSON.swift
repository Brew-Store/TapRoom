// TapSourceJSON.swift
//
// Taproom v1.0.0 — generates the dual-format source.json.
// Foundation only, host-testable.
//
// One file, two readers (the BrewStore-Source trick):
//   - `"bruStoreVersion": 1` marks it BrewStore native, so
//     BrewStore reads apps, tweaks, and every payment field.
//   - The same document carries an AltStore-family `apps` array
//     with both `bundleID` and `bundleIdentifier`, a `versions`
//     array per app, `minOSVersion`, `localizedDescription`, and
//     a per-app `patreon` object, so AltStore / ESign-family
//     readers parse it too. (BrewStore's own AltStore-family path
//     is exercised against this output in the round-trip host
//     test, with `bruStoreVersion` stripped.)
//
// Field names are exactly what BrewStore's parser reads — see
// BrewStore SOURCE-FORMAT.md / BrewSourceParser.swift. Unknown
// fields preserved from an import are merged back underneath:
// keys Taproom generates always win, so editing a field can never
// be shadowed by a stale preserved copy.

import Foundation

enum TapSourceJSON {

    /// The source document as a JSON object.
    /// `iconURLRewrites` maps a local icon file name (picked /
    /// extracted, stored on the phone) to the hosted URL it will
    /// have after publishing; without a rewrite a local-only icon
    /// falls back to the typed iconURL, and is omitted when there
    /// is none (validation warns about that case plainly).
    static func jsonObject(project: TapProject,
                           iconURLRewrites: [String: String] = [:]) -> [String: Any] {
        var root: [String: Any] = [:]
        // Preserved unknown root keys first — generated keys win.
        for (key, value) in project.extraRootFields {
            root[key] = value.anyValue
        }
        root["bruStoreVersion"] = 1
        root["name"] = project.title
        if !project.identifier.isEmpty { root["identifier"] = project.identifier }
        if !project.subtitle.isEmpty { root["subtitle"] = project.subtitle }
        if !project.projectDescription.isEmpty {
            root["description"] = project.projectDescription
        }
        if let icon = resolvedIconURL(iconURL: project.iconURL,
                                      iconFileName: project.iconFileName,
                                      rewrites: iconURLRewrites) {
            root["iconURL"] = icon
        }
        if !project.websiteURL.isEmpty { root["website"] = project.websiteURL }
        if !project.tintColorHex.isEmpty { root["tintColor"] = project.tintColorHex }
        root["apps"] = project.apps.map {
            appObject($0, iconURLRewrites: iconURLRewrites)
        }
        if !project.tweaks.isEmpty {
            root["tweaks"] = project.tweaks.map {
                tweakObject($0, iconURLRewrites: iconURLRewrites)
            }
        }
        return root
    }

    /// Pretty-printed, sorted-keys JSON — readable in Files and
    /// diff-friendly in a GitHub repo.
    static func generate(project: TapProject,
                         iconURLRewrites: [String: String] = [:]) -> Data {
        let object = jsonObject(project: project, iconURLRewrites: iconURLRewrites)
        let data = (try? JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]))
            ?? Data("{}".utf8)
        return data + Data("\n".utf8)
    }

    /// The brewstore:// add-source link for a published source URL.
    /// Form per BrewStore's URL-code handling
    /// (brewstore://source?url=<percent-encoded>).
    static func brewStoreLink(forSourceURL sourceURL: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = sourceURL.addingPercentEncoding(
            withAllowedCharacters: allowed) ?? sourceURL
        return "brewstore://source?url=\(encoded)"
    }

    // MARK: - Apps

    static func appObject(_ app: TapApp,
                          iconURLRewrites: [String: String] = [:]) -> [String: Any] {
        var dict: [String: Any] = [:]
        for (key, value) in app.extraFields {
            dict[key] = value.anyValue
        }
        dict["name"] = app.name
        dict["bundleID"] = app.bundleID
        // AltStore-family spelling of the same value.
        dict["bundleIdentifier"] = app.bundleID
        if !app.developerName.isEmpty { dict["developerName"] = app.developerName }
        if !app.subtitle.isEmpty { dict["subtitle"] = app.subtitle }
        dict["version"] = app.version
        if let date = app.versionDate {
            dict["versionDate"] = TapDates.string(from: date)
        }
        if !app.versionDescription.isEmpty {
            dict["versionDescription"] = app.versionDescription
        }
        if !app.appDescription.isEmpty {
            // Both spellings: BrewStore reads localizedDescription
            // first, AltStore's spec calls it localizedDescription.
            dict["description"] = app.appDescription
            dict["localizedDescription"] = app.appDescription
        }
        dict["downloadURL"] = app.downloadURL
        if let icon = resolvedIconURL(iconURL: app.iconURL,
                                      iconFileName: app.iconFileName,
                                      rewrites: iconURLRewrites) {
            dict["iconURL"] = icon
        }
        let shots = app.screenshots
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !shots.isEmpty { dict["screenshots"] = shots }
        if !app.category.isEmpty { dict["category"] = app.category }
        if let size = app.sizeBytes, size > 0 {
            dict["size"] = NSNumber(value: size)
        }
        if !app.minimumOSVersion.isEmpty {
            dict["minimumOSVersion"] = app.minimumOSVersion
            // AltStore's per-version key, also read by BrewStore.
            dict["minOSVersion"] = app.minimumOSVersion
        }
        dict["versions"] = versionsArray(app)
        applyPayment(app, to: &dict)
        return dict
    }

    /// AltStore-style versions array: the authored version first,
    /// then any older entries preserved from an import. Values
    /// agree with the flat fields, so BrewStore's versions merge
    /// (latest entry wins) changes nothing.
    private static func versionsArray(_ app: TapApp) -> [Any] {
        var latest: [String: Any] = [:]
        latest["version"] = app.version
        if let date = app.versionDate {
            latest["date"] = TapDates.string(from: date)
        }
        if !app.versionDescription.isEmpty {
            latest["localizedDescription"] = app.versionDescription
        }
        latest["downloadURL"] = app.downloadURL
        if let size = app.sizeBytes, size > 0 {
            latest["size"] = NSNumber(value: size)
        }
        if !app.minimumOSVersion.isEmpty {
            latest["minOSVersion"] = app.minimumOSVersion
        }
        var out: [Any] = [latest]
        out.append(contentsOf: app.olderVersions.map { $0.anyValue })
        return out
    }

    /// Payment fields, exactly the set BrewStore's parser reads.
    /// A free app emits none of them — even if a price was typed
    /// and then the kind switched back to Free, the output matches
    /// the chosen kind (validation flags the stray price).
    private static func applyPayment(_ app: TapApp, to dict: inout [String: Any]) {
        // Clear any preserved payment keys first: the authored
        // payment state is the truth, a stale preserved `patreon`
        // object must never resurrect a Pay button.
        for key in ["price", "currency", "paymentType", "paymentURL",
                    "patreonURL", "paymentVerificationURL", "patreon"] {
            dict.removeValue(forKey: key)
        }
        switch app.paymentKind {
        case .free:
            break
        case .url, .inApp:
            if let price = app.price, price > 0 {
                dict["price"] = NSNumber(value: price)
                dict["currency"] = app.currency.isEmpty ? "USD" : app.currency
            }
            dict["paymentType"] = app.paymentKind.rawValue
            if !app.paymentURL.isEmpty { dict["paymentURL"] = app.paymentURL }
            if !app.paymentVerificationURL.isEmpty {
                dict["paymentVerificationURL"] = app.paymentVerificationURL
            }
        case .patreon:
            if let price = app.price, price > 0 {
                dict["price"] = NSNumber(value: price)
                dict["currency"] = app.currency.isEmpty ? "USD" : app.currency
            }
            dict["paymentType"] = "patreon"
            if !app.patreonURL.isEmpty { dict["patreonURL"] = app.patreonURL }
            // AltStore-family form: per-app patreon object. This is
            // also where BrewStore reads the tiers from, in both
            // its native and AltStore-family paths.
            var patreon: [String: Any] = [:]
            if let price = app.price, price > 0 {
                patreon["pledge"] = NSNumber(value: price)
                patreon["currency"] = app.currency.isEmpty ? "USD" : app.currency
            }
            let tiers = app.patreonTiers
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !tiers.isEmpty { patreon["tiers"] = tiers }
            if !patreon.isEmpty { dict["patreon"] = patreon }
        }
    }

    // MARK: - Tweaks

    static func tweakObject(_ tweak: TapTweak,
                            iconURLRewrites: [String: String] = [:]) -> [String: Any] {
        var dict: [String: Any] = [:]
        for (key, value) in tweak.extraFields {
            dict[key] = value.anyValue
        }
        dict["name"] = tweak.name
        dict["bundleID"] = tweak.bundleID
        dict["bundleIdentifier"] = tweak.bundleID
        if !tweak.version.isEmpty { dict["version"] = tweak.version }
        dict["downloadURL"] = tweak.downloadURL
        if !tweak.tweakDescription.isEmpty {
            dict["description"] = tweak.tweakDescription
            dict["localizedDescription"] = tweak.tweakDescription
        }
        if !tweak.type.isEmpty { dict["type"] = tweak.type }
        if !tweak.category.isEmpty { dict["category"] = tweak.category }
        if let size = tweak.sizeBytes, size > 0 {
            dict["size"] = NSNumber(value: size)
        }
        if let icon = resolvedIconURL(iconURL: tweak.iconURL,
                                      iconFileName: tweak.iconFileName,
                                      rewrites: iconURLRewrites) {
            dict["iconURL"] = icon
        }
        return dict
    }

    // MARK: - Icons

    /// The iconURL to emit: a hosted rewrite for a local icon wins,
    /// then the typed URL. A local-only icon with no rewrite and no
    /// typed URL emits nothing (a file path would be useless to
    /// every reader).
    static func resolvedIconURL(iconURL: String, iconFileName: String?,
                                rewrites: [String: String]) -> String? {
        if let iconFileName, let hosted = rewrites[iconFileName], !hosted.isEmpty {
            return hosted
        }
        let typed = iconURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? nil : typed
    }
}
