// TapPreviewRules.swift
//
// TapRoom v1.0.5 — what BrewStore will actually show for the
// project being edited, as pure rules. Foundation only, no
// SwiftUI: host tests run this file under plain swiftc.
//
// Devon asked for the preview to look EXACTLY like BrewStore's
// source viewer (BrewSourceDetailView + BruAppDetailView +
// BruTweakDetailView). The views copy BrewStore's layout values;
// this file copies its *decisions* — the fallbacks BrewStore's
// parser (BrewSourceParser.buildApp / buildTweak) and button
// logic (payButtonLabel) apply to the JSON TapRoom emits:
//
//   - An empty app name shows the bundle ID, then "Unknown App"
//     (stringField treats "" as absent). Same for tweaks.
//   - The button is decided by the emitted payment fields: a
//     Free-kind app emits none, so BrewStore shows Get even if a
//     stray price was typed; a paid kind always emits
//     paymentType, so the button is the price, or "Pay".
//   - Description is the long description; when only version
//     notes were authored, BrewStore's parser hoists them from
//     the versions entry's localizedDescription into Description
//     AND shows them in About — the preview reproduces that
//     faithfully instead of hiding it.
//   - A tweak badge comes from the authored type; with no type
//     it is inferred from the download file name, then DEB when
//     a download URL exists, else TWEAK.
//   - URL validity mirrors BruSourceParser.resolveURL (trim,
//     scheme check, percent-encode, relative resolution), so a
//     button BrewStore would disable is disabled here too.
//
// Two things BrewStore never shows, so the preview doesn't
// either: the source subtitle and description. TapRoom emits
// both keys, but BrewStore's parser does not read them into
// BruSource (subtitle is always ""), so its source page has no
// such lines. The preview telling that truth is the point.

import Foundation

enum TapPreviewRules {

    // MARK: - Source header

    /// The name on BrewStore's source page: the authored title,
    /// else the published URL's host (BrewStore falls back to
    /// the name the source was added under), else a plain label
    /// for a project that has neither yet.
    static func sourceDisplayName(_ project: TapProject) -> String {
        if !project.title.isEmpty { return project.title }
        if let host = URL(string: project.publishedURL)?.host, !host.isEmpty {
            return host
        }
        return "Untitled source"
    }

    /// The URL line under the source name: where the source is
    /// live, or where a GitHub publish will put it. Nil when
    /// neither is known — BrewStore always has a URL, a project
    /// that was never published and has no repo set does not,
    /// and inventing one would be a lie.
    static func sourceURLString(_ project: TapProject) -> String? {
        let published = project.publishedURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !published.isEmpty { return published }
        let owner = project.gitHubOwner
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let repo = project.gitHubRepo
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !owner.isEmpty, !repo.isEmpty {
            return "https://raw.githubusercontent.com/\(owner)/\(repo)/main/source.json"
        }
        return nil
    }

    /// BrewStore's HTTP warning row condition (BruSource.isHTTP).
    static func isHTTP(_ urlString: String?) -> Bool {
        guard let urlString, let url = URL(string: urlString) else { return false }
        return url.scheme?.lowercased() == "http"
    }

    /// The format badge BrewStore shows for a TapRoom source:
    /// bruStoreVersion 1 parses as .bruStore, rawValue
    /// "BrewStore".
    static let formatBadge = "BrewStore"

    // MARK: - Apps

    /// Parser name fallback: name, else bundle ID, else
    /// "Unknown App". "" counts as absent; whitespace does not
    /// (stringField checks isEmpty only) — mirrored exactly.
    static func appDisplayName(_ app: TapApp) -> String {
        if !app.name.isEmpty { return app.name }
        if !app.bundleID.isEmpty { return app.bundleID }
        return "Unknown App"
    }

    /// True when BrewStore will treat the app as paid. Decided
    /// by the emitted fields: paid kinds always emit
    /// paymentType; Free emits no payment fields at all, even
    /// with a stray price typed (validation flags that price).
    static func isPaid(_ app: TapApp) -> Bool {
        app.paymentKind != .free
    }

    /// payButtonLabel for a user who has not purchased: Get for
    /// free, the formatted price for paid, "Pay" when paid with
    /// no price. Price formatting is TapApp.priceText, which
    /// already mirrors BruApp.priceText (en_US_POSIX, no space,
    /// "/mo" for Patreon).
    static func buttonLabel(_ app: TapApp) -> String {
        if !isPaid(app) { return "Get" }
        return app.priceText ?? "Pay"
    }

    /// The detail page's Description text. BrewStore reads
    /// localizedDescription, then description, then the latest
    /// versions entry's localizedDescription — and TapRoom
    /// writes the version notes into that entry. So: authored
    /// long description when present, else the version notes.
    static func descriptionText(_ app: TapApp) -> String {
        if !app.appDescription.isEmpty { return app.appDescription }
        return app.versionDescription
    }

    /// The detail page's About text: version notes only, never
    /// the long description.
    static func aboutText(_ app: TapApp) -> String {
        app.versionDescription
    }

    /// Screenshot URLs as BrewStore will hold them: TapRoom
    /// emits the trimmed, non-empty strings; the parser resolves
    /// each and drops the ones that do not resolve.
    static func screenshotURLs(_ app: TapApp, base: URL?) -> [URL] {
        app.screenshots
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .compactMap { resolvedURL($0, base: base) }
    }

    /// The detail page's info card, BrewStore's exact rows and
    /// "—" fallbacks. Size is emitted only when positive, so a
    /// zero/absent size shows "—" exactly as BrewStore does.
    static func infoRows(_ app: TapApp, sourceName: String)
        -> [(label: String, value: String)] {
        [
            ("Category", app.category.isEmpty ? "—" : app.category),
            ("Source", sourceName.isEmpty ? "—" : sourceName),
            ("Size", (app.sizeBytes ?? 0) > 0
                ? ByteCountFormatter.string(fromByteCount: app.sizeBytes ?? 0,
                                            countStyle: .file)
                : "—"),
            ("Minimum iOS", app.minimumOSVersion.isEmpty
                ? "—" : app.minimumOSVersion),
            ("Bundle ID", app.bundleID.isEmpty ? "—" : app.bundleID),
        ]
    }

    // MARK: - Tweaks

    /// Parser name fallback: name, else bundle ID, else
    /// "Unknown Tweak".
    static func tweakDisplayName(_ tweak: TapTweak) -> String {
        if !tweak.name.isEmpty { return tweak.name }
        if !tweak.bundleID.isEmpty { return tweak.bundleID }
        return "Unknown Tweak"
    }

    /// BruTweakType.badge for the authored tweak, following
    /// buildTweak: an authored type decides (known types
    /// uppercased, anything else TWEAK — BrewStore's type init
    /// never fails, it lands on .unknown); with no authored
    /// type, the download file name decides; a download URL
    /// with no recognisable extension is DEB; no type and no
    /// download URL is TWEAK.
    static func tweakBadge(_ tweak: TapTweak, base: URL?) -> String {
        if !tweak.type.isEmpty {
            let lower = tweak.type.lowercased()
            return TapTweak.knownTypes.contains(lower)
                ? lower.uppercased() : "TWEAK"
        }
        if let url = downloadURL(tweak.downloadURL, base: base) {
            let name = url.lastPathComponent.lowercased()
            for type in TapTweak.knownTypes where name.hasSuffix(".\(type)") {
                return type.uppercased()
            }
            return "DEB"
        }
        return "TWEAK"
    }

    // MARK: - URLs (BruSourceParser.resolveURL, mirrored)

    /// The download URL BrewStore will hold, or nil — nil is
    /// what disables the Get/Pay button and turns a tweak's
    /// Download button into "No download".
    static func downloadURL(_ raw: String, base: URL?) -> URL? {
        resolvedURL(raw, base: base)
    }

    static func resolvedURL(_ raw: String, base: URL?) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // Reject a malformed scheme ("ht tp://…") before
        // encoding, exactly as BrewStore does.
        if let range = trimmed.range(of: "://"),
           !isValidScheme(String(trimmed[..<range.lowerBound])) {
            return nil
        }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~:/?#[]@!$&'()*+,;=%")
        let encoded = trimmed.addingPercentEncoding(
            withAllowedCharacters: allowed) ?? trimmed
        if let url = URL(string: encoded), url.scheme != nil {
            return url
        }
        if let base, let url = URL(string: encoded, relativeTo: base) {
            return url.absoluteURL
        }
        return URL(string: encoded)
    }

    /// RFC 3986 scheme check, BrewStore's isValidScheme.
    static func isValidScheme(_ scheme: String) -> Bool {
        guard let first = scheme.utf8.first,
              (first >= 65 && first <= 90) || (first >= 97 && first <= 122)
        else { return false }
        return scheme.utf8.allSatisfy { byte in
            (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
                || (byte >= 48 && byte <= 57)
                || byte == 43 || byte == 45 || byte == 46
        }
    }

    // MARK: - Search + empty state (BrewSourceDetailView)

    /// BrewStore's in-source search: apps match on name,
    /// developer, or category (case-insensitive substring).
    static func filteredApps(_ apps: [TapApp], search: String) -> [TapApp] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return apps }
        let lower = query.lowercased()
        return apps.filter {
            appDisplayName($0).lowercased().contains(lower)
                || $0.developerName.lowercased().contains(lower)
                || $0.category.lowercased().contains(lower)
        }
    }

    /// Tweaks match on name, description, or category.
    static func filteredTweaks(_ tweaks: [TapTweak], search: String) -> [TapTweak] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return tweaks }
        let lower = query.lowercased()
        return tweaks.filter {
            tweakDisplayName($0).lowercased().contains(lower)
                || $0.tweakDescription.lowercased().contains(lower)
                || $0.category.lowercased().contains(lower)
        }
    }

    /// BrewStore's exact empty-section wording.
    static func emptyStateText(searching: Bool) -> String {
        searching
            ? "No apps or tweaks match that search."
            : "No apps or tweaks in this source yet. Tap Refresh to fetch it again."
    }
}

// MARK: - Precomputed row models (v1.0.6 performance pass)
//
// PreviewView used to re-derive every row's display name,
// button label (a NumberFormatter per paid app) and download
// URL validity on every render, and re-filter with per-field
// lowercasing on every search keystroke. With 200+ apps that
// is the lag Devon reported. Rows are now modelled once when
// the preview opens (the project is a snapshot at push time,
// so the models cannot go stale), search runs over
// pre-lowercased fields, and row views are Equatable on their
// rendered fields so SwiftUI can skip unchanged rows. Every
// value still comes from the rules above — same labels, same
// disabled state, same search matches (host-tested for
// equivalence with filteredApps/filteredTweaks).

struct TapPreviewAppRow: Identifiable, Equatable, Sendable {
    var app: TapApp
    var displayName: String
    var developerName: String
    var version: String
    var buttonLabel: String
    var downloadDisabled: Bool
    /// Pre-lowercased name / developer / category, the fields
    /// BrewStore's in-source search matches on.
    var searchFields: [String]

    var id: String { app.id }

    static func == (lhs: TapPreviewAppRow, rhs: TapPreviewAppRow) -> Bool {
        // Rendered fields only: an edit to a field the row does
        // not show (description, screenshots…) must not force
        // the row to re-render. The detail sheet reads the app
        // from the current models array at tap time.
        lhs.app.id == rhs.app.id
            && lhs.displayName == rhs.displayName
            && lhs.developerName == rhs.developerName
            && lhs.version == rhs.version
            && lhs.buttonLabel == rhs.buttonLabel
            && lhs.downloadDisabled == rhs.downloadDisabled
            && lhs.app.iconURL == rhs.app.iconURL
            && lhs.app.iconFileName == rhs.app.iconFileName
    }
}

struct TapPreviewTweakRow: Identifiable, Equatable, Sendable {
    var tweak: TapTweak
    var displayName: String
    var badge: String
    var version: String
    var tweakDescription: String
    var hasDownload: Bool
    var searchFields: [String]

    var id: String { tweak.id }

    static func == (lhs: TapPreviewTweakRow, rhs: TapPreviewTweakRow) -> Bool {
        lhs.tweak.id == rhs.tweak.id
            && lhs.displayName == rhs.displayName
            && lhs.badge == rhs.badge
            && lhs.version == rhs.version
            && lhs.tweakDescription == rhs.tweakDescription
            && lhs.hasDownload == rhs.hasDownload
    }
}

extension TapPreviewRules {

    static func appRows(_ apps: [TapApp], base: URL?) -> [TapPreviewAppRow] {
        apps.map { app in
            let name = appDisplayName(app)
            return TapPreviewAppRow(
                app: app,
                displayName: name,
                developerName: app.developerName,
                version: app.version,
                buttonLabel: buttonLabel(app),
                downloadDisabled: downloadURL(app.downloadURL, base: base) == nil,
                searchFields: [name.lowercased(),
                               app.developerName.lowercased(),
                               app.category.lowercased()])
        }
    }

    static func tweakRows(_ tweaks: [TapTweak], base: URL?) -> [TapPreviewTweakRow] {
        tweaks.map { tweak in
            let name = tweakDisplayName(tweak)
            return TapPreviewTweakRow(
                tweak: tweak,
                displayName: name,
                badge: tweakBadge(tweak, base: base),
                version: tweak.version,
                tweakDescription: tweak.tweakDescription,
                hasDownload: downloadURL(tweak.downloadURL, base: base) != nil,
                searchFields: [name.lowercased(),
                               tweak.tweakDescription.lowercased(),
                               tweak.category.lowercased()])
        }
    }

    /// Same matches as filteredApps, over precomputed fields.
    static func filteredAppRows(_ rows: [TapPreviewAppRow],
                                search: String) -> [TapPreviewAppRow] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return rows }
        let lower = query.lowercased()
        return rows.filter { row in
            row.searchFields.contains { $0.contains(lower) }
        }
    }

    /// Same matches as filteredTweaks, over precomputed fields.
    static func filteredTweakRows(_ rows: [TapPreviewTweakRow],
                                  search: String) -> [TapPreviewTweakRow] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return rows }
        let lower = query.lowercased()
        return rows.filter { row in
            row.searchFields.contains { $0.contains(lower) }
        }
    }
}
