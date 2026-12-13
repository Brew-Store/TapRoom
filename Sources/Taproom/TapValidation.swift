// TapValidation.swift
//
// Taproom v1.0.0 — pre-export / pre-publish checks, problems
// stated plainly. Foundation only, host-testable.
//
// Errors block GitHub publishing (the source would be broken in
// BrewStore); warnings do not (the source works, it just looks
// unfinished). The duplicate bundleID@version check is the whole
// point of validating before publish: that exact duplicate made
// app rows vanish in BrewStore (v1.3.1 build 28), because
// SwiftUI drops rows that share an identity.

import Foundation

struct TapIssue: Identifiable, Equatable, Sendable {
    enum Severity: String, Sendable {
        case error
        case warning
    }
    var id: String
    var severity: Severity
    /// What the problem is attached to, e.g. "My App" or "Source".
    var subject: String
    var message: String

    init(severity: Severity, subject: String, message: String) {
        self.id = "\(severity.rawValue)|\(subject)|\(message)"
        self.severity = severity
        self.subject = subject
        self.message = message
    }
}

enum TapValidation {

    static func validate(project: TapProject) -> [TapIssue] {
        var issues: [TapIssue] = []
        validateSource(project, into: &issues)
        validateApps(project, into: &issues)
        validateTweaks(project, into: &issues)
        // Errors first, then warnings, stable within each group.
        return issues.filter { $0.severity == .error }
            + issues.filter { $0.severity == .warning }
    }

    static func errors(in issues: [TapIssue]) -> [TapIssue] {
        issues.filter { $0.severity == .error }
    }

    // MARK: - Source

    private static func validateSource(_ project: TapProject,
                                       into issues: inout [TapIssue]) {
        let subject = "Source"
        if project.title.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(TapIssue(severity: .error, subject: subject,
                message: "The source has no name. BrewStore would show the URL instead."))
        }
        if project.identifier.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(TapIssue(severity: .error, subject: subject,
                message: "The source has no identifier. Give it a reverse-domain id like com.example.myrepo."))
        } else if !isReverseDomain(project.identifier) {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "Identifier “\(project.identifier)” is not reverse-domain shaped (like com.example.myrepo). It will still work, but other sources use that form."))
        }
        if project.apps.isEmpty && project.tweaks.isEmpty {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "The source has no apps or tweaks yet — it would open empty in BrewStore."))
        }
        checkURL(project.websiteURL, field: "Website", subject: subject,
                 required: false, into: &issues)
        checkURL(project.iconURL, field: "Icon URL", subject: subject,
                 required: false, into: &issues)
        if project.iconFileName != nil,
           project.iconURL.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "The source icon is only on this phone. Publishing to GitHub hosts it; a plain export would leave the source without an icon."))
        } else if project.iconFileName == nil,
                  project.iconURL.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "No source icon — BrewStore shows a letter tile instead."))
        }
        if !project.tintColorHex.isEmpty, !isHexColor(project.tintColorHex) {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "Tint colour “\(project.tintColorHex)” is not a hex colour like #FF9500, so readers will ignore it."))
        }
    }

    // MARK: - Apps

    private static func validateApps(_ project: TapProject,
                                     into issues: inout [TapIssue]) {
        // Duplicate row identity: the vanishing-rows bug.
        var byIdentity: [String: [TapApp]] = [:]
        for app in project.apps where !app.bundleID.isEmpty && !app.version.isEmpty {
            byIdentity[app.rowIdentity, default: []].append(app)
        }
        for (identity, apps) in byIdentity where apps.count > 1 {
            let names = apps.map { "“\($0.name.isEmpty ? $0.bundleID : $0.name)”" }
                .joined(separator: ", ")
            issues.append(TapIssue(severity: .error, subject: "Apps",
                message: "\(names) share the same bundle ID and version (\(identity)). In BrewStore, apps with the same bundle ID + version make each other's rows disappear. Remove the duplicate or change a version."))
        }
        // Same bundle ID, different versions: legal, but unusual —
        // BrewStore's update check matches by bundle ID.
        var versionsByBundle: [String: Set<String>] = [:]
        for app in project.apps where !app.bundleID.isEmpty {
            versionsByBundle[app.bundleID, default: []].insert(app.version)
        }
        for (bundleID, versions) in versionsByBundle where versions.count > 1 {
            issues.append(TapIssue(severity: .warning, subject: "Apps",
                message: "\(bundleID) appears at \(versions.count) versions (\(versions.sorted().joined(separator: ", "))). BrewStore lists them all; usually a source carries only the latest version of an app."))
        }
        // Bundle IDs differing only by case: distinct rows, but a
        // classic authoring slip.
        var byLowercased: [String: Set<String>] = [:]
        for app in project.apps where !app.bundleID.isEmpty {
            byLowercased[app.bundleID.lowercased(), default: []].insert(app.bundleID)
        }
        for (_, variants) in byLowercased where variants.count > 1 {
            issues.append(TapIssue(severity: .warning, subject: "Apps",
                message: "Bundle IDs \(variants.sorted().joined(separator: " and ")) differ only by capitalisation. iOS treats bundle IDs case-sensitively — check this is intended."))
        }

        for app in project.apps {
            validateApp(app, into: &issues)
        }
    }

    private static func validateApp(_ app: TapApp, into issues: inout [TapIssue]) {
        let subject = app.name.isEmpty
            ? (app.bundleID.isEmpty ? "Unnamed app" : app.bundleID)
            : app.name
        if app.name.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(TapIssue(severity: .error, subject: subject,
                message: "This app has no name."))
        }
        if app.bundleID.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(TapIssue(severity: .error, subject: subject,
                message: "No bundle ID. BrewStore needs it to tell apps apart and to spot updates."))
        } else if !isReverseDomain(app.bundleID) {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "Bundle ID “\(app.bundleID)” is not reverse-domain shaped (like com.example.app)."))
        }
        if app.version.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(TapIssue(severity: .error, subject: subject,
                message: "No version. BrewStore needs it for the app row and update checks."))
        }
        checkURL(app.downloadURL, field: "Download URL", subject: subject,
                 required: true, into: &issues)
        if isValidHTTPURL(app.downloadURL) {
            let lower = app.downloadURL.lowercased()
            if lower.hasPrefix("http://") {
                issues.append(TapIssue(severity: .warning, subject: subject,
                    message: "The download URL is http, not https — anyone on the same network can see (and swap) the download."))
            }
            let path = URL(string: app.downloadURL)?.path.lowercased() ?? ""
            if !path.hasSuffix(".ipa"), !path.hasSuffix(".tipa") {
                issues.append(TapIssue(severity: .warning, subject: subject,
                    message: "The download URL does not end in .ipa or .tipa. If it is a web page rather than the file itself, BrewStore cannot install it."))
            }
        }
        checkURL(app.iconURL, field: "Icon URL", subject: subject,
                 required: false, into: &issues)
        if app.iconFileName != nil,
           app.iconURL.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "The icon is only on this phone. Publishing to GitHub hosts it; a plain export would leave this app without an icon."))
        } else if app.iconFileName == nil,
                  app.iconURL.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "No icon — BrewStore shows a letter tile instead."))
        }
        for (index, shot) in app.screenshots.enumerated() {
            checkURL(shot, field: "Screenshot \(index + 1)", subject: subject,
                     required: false, into: &issues)
        }
        if app.screenshots.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "No screenshots — the app page in BrewStore will have no gallery."))
        }
        if app.appDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "No description — the app page will have nothing to read."))
        }
        if app.sizeBytes == nil || (app.sizeBytes ?? 0) <= 0 {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "No file size — BrewStore cannot show how big the download is."))
        }
        if app.minimumOSVersion.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "No minimum iOS version — BrewStore cannot warn people whose iOS is too old."))
        }
        if app.versionDate == nil {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "No version date — BrewStore cannot show when this version came out."))
        }
        validatePayment(app, subject: subject, into: &issues)
    }

    private static func validatePayment(_ app: TapApp, subject: String,
                                        into issues: inout [TapIssue]) {
        switch app.paymentKind {
        case .free:
            if let price = app.price, price > 0 {
                issues.append(TapIssue(severity: .error, subject: subject,
                    message: "A price (\(app.priceText ?? "\(price)")) is set but the payment route is Free. In BrewStore a price alone makes the app paid with nowhere to pay. Pick a payment route or clear the price."))
            }
        case .url, .inApp:
            if app.paymentURL.trimmingCharacters(in: .whitespaces).isEmpty {
                issues.append(TapIssue(severity: .error, subject: subject,
                    message: "This app is paid but has no checkout URL — the Pay button would have nowhere to go."))
            } else {
                checkURL(app.paymentURL, field: "Checkout URL", subject: subject,
                         required: true, into: &issues)
            }
            if !app.paymentVerificationURL.isEmpty {
                if !isHTTPSURL(app.paymentVerificationURL) {
                    issues.append(TapIssue(severity: .error, subject: subject,
                        message: "The unlock-code verification URL must be https — BrewStore refuses to check codes over plain http, so no code would ever work."))
                }
            }
            if app.price == nil || (app.price ?? 0) <= 0 {
                issues.append(TapIssue(severity: .warning, subject: subject,
                    message: "No price set — the button just says “Pay” instead of showing the amount."))
            }
        case .patreon:
            if app.patreonURL.trimmingCharacters(in: .whitespaces).isEmpty {
                issues.append(TapIssue(severity: .error, subject: subject,
                    message: "This is a Patreon app but has no Patreon page URL — BrewStore cannot tell whose pledge to verify, so nobody could unlock it."))
            } else {
                checkURL(app.patreonURL, field: "Patreon URL", subject: subject,
                         required: true, into: &issues)
                if let host = URL(string: app.patreonURL)?.host?.lowercased(),
                   host != "patreon.com", !host.hasSuffix(".patreon.com") {
                    issues.append(TapIssue(severity: .warning, subject: subject,
                        message: "The Patreon URL is not on patreon.com. BrewStore matches pledges by this URL, so it must be the creator's real Patreon page."))
                }
            }
            if app.price == nil || (app.price ?? 0) <= 0 {
                issues.append(TapIssue(severity: .warning, subject: subject,
                    message: "No monthly pledge amount — any active pledge to the creator would unlock the app, and the button just says “Pay”."))
            }
        }
        if app.paymentKind != .free,
           !app.currency.isEmpty,
           app.currency.count != 3 {
            issues.append(TapIssue(severity: .warning, subject: subject,
                message: "Currency “\(app.currency)” is not a 3-letter code like USD or EUR — the price may display oddly."))
        }
    }

    // MARK: - Tweaks

    private static func validateTweaks(_ project: TapProject,
                                       into issues: inout [TapIssue]) {
        var seen: [String: Int] = [:]
        for tweak in project.tweaks where !tweak.bundleID.isEmpty {
            seen[tweak.bundleID, default: 0] += 1
        }
        for (bundleID, count) in seen where count > 1 {
            issues.append(TapIssue(severity: .warning, subject: "Tweaks",
                message: "Tweak \(bundleID) appears \(count) times. BrewStore lists them all — check this is intended."))
        }
        for tweak in project.tweaks {
            let subject = tweak.name.isEmpty
                ? (tweak.bundleID.isEmpty ? "Unnamed tweak" : tweak.bundleID)
                : tweak.name
            if tweak.name.trimmingCharacters(in: .whitespaces).isEmpty {
                issues.append(TapIssue(severity: .error, subject: subject,
                    message: "This tweak has no name."))
            }
            if tweak.bundleID.trimmingCharacters(in: .whitespaces).isEmpty {
                issues.append(TapIssue(severity: .error, subject: subject,
                    message: "No bundle ID for this tweak."))
            }
            checkURL(tweak.downloadURL, field: "Download URL", subject: subject,
                     required: true, into: &issues)
            checkURL(tweak.iconURL, field: "Icon URL", subject: subject,
                     required: false, into: &issues)
            if tweak.version.trimmingCharacters(in: .whitespaces).isEmpty {
                issues.append(TapIssue(severity: .warning, subject: subject,
                    message: "No version for this tweak."))
            }
            if tweak.type.isEmpty {
                issues.append(TapIssue(severity: .warning, subject: subject,
                    message: "No tweak type — BrewStore guesses from the file name."))
            } else if !TapTweak.knownTypes.contains(tweak.type.lowercased()) {
                issues.append(TapIssue(severity: .warning, subject: subject,
                    message: "Tweak type “\(tweak.type)” is not one BrewStore knows (\(TapTweak.knownTypes.joined(separator: ", "))) — it will guess from the file name."))
            }
            if tweak.tweakDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(TapIssue(severity: .warning, subject: subject,
                    message: "No description for this tweak."))
            }
        }
    }

    // MARK: - URL helpers

    /// A URL BrewStore can actually fetch: http/https scheme, a
    /// host, and no spaces (BrewStore percent-encodes spaces, but
    /// an authored URL with spaces is almost always a paste slip).
    static func isValidHTTPURL(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" "),
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    static func isHTTPSURL(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidHTTPURL(trimmed),
              let scheme = URL(string: trimmed)?.scheme?.lowercased() else { return false }
        return scheme == "https"
    }

    private static func checkURL(_ text: String, field: String, subject: String,
                                 required: Bool, into issues: inout [TapIssue]) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if required {
                issues.append(TapIssue(severity: .error, subject: subject,
                    message: "\(field) is missing."))
            }
            return
        }
        if !isValidHTTPURL(trimmed) {
            issues.append(TapIssue(severity: .error, subject: subject,
                message: "\(field) “\(trimmed)” is not a valid http/https URL."))
        }
    }

    static func isReverseDomain(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy {
                $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_"
            }
        }
    }

    static func isHexColor(_ text: String) -> Bool {
        var hex = text.trimmingCharacters(in: .whitespaces)
        if hex.hasPrefix("#") { hex.removeFirst() }
        return (hex.count == 6 || hex.count == 3)
            && hex.allSatisfy { $0.isHexDigit }
    }
}
