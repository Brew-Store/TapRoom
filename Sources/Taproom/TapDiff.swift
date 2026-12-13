// TapDiff.swift
//
// Taproom v1.0.0 — what changed between the live source and the
// project about to overwrite it. Foundation only, host-testable.
//
// The live document is imported with TapImport and compared
// field-by-field against the authored project, so the diff speaks
// in authoring terms ("version 1.2 → 1.3", "download URL changed")
// instead of raw JSON. Apps and tweaks match by bundle ID (first
// occurrence wins, like BrewStore's dedupe).

import Foundation

struct TapDiffEntry: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case added
        case removed
        case changed
        case source
    }
    var id: String { "\(kind.rawValue)|\(text)" }
    var kind: Kind
    var text: String
}

enum TapDiff {

    /// Diff lines for `current` against the `live` project.
    /// Empty means the live source already matches.
    static func diff(live: TapProject, current: TapProject) -> [TapDiffEntry] {
        var out: [TapDiffEntry] = []
        diffSource(live: live, current: current, into: &out)
        diffApps(live: live.apps, current: current.apps, into: &out)
        diffTweaks(live: live.tweaks, current: current.tweaks, into: &out)
        return out
    }

    // MARK: - Source fields

    private static func diffSource(live: TapProject, current: TapProject,
                                   into out: inout [TapDiffEntry]) {
        func field(_ label: String, _ a: String, _ b: String) {
            if a != b {
                out.append(TapDiffEntry(kind: .source,
                    text: "Source \(label): \(shown(a)) → \(shown(b))"))
            }
        }
        field("name", live.title, current.title)
        field("subtitle", live.subtitle, current.subtitle)
        field("description", live.projectDescription, current.projectDescription)
        field("identifier", live.identifier, current.identifier)
        field("website", live.websiteURL, current.websiteURL)
        field("tint colour", live.tintColorHex, current.tintColorHex)
        // A local icon about to be hosted reads as an icon change
        // only when the live source has a different (or no) icon.
        let currentIcon = current.iconFileName != nil
            ? "(icon from this phone)" : current.iconURL
        if live.iconURL != current.iconURL || current.iconFileName != nil {
            if !(live.iconURL.isEmpty && currentIcon.isEmpty) {
                out.append(TapDiffEntry(kind: .source,
                    text: "Source icon: \(shown(live.iconURL)) → \(shown(currentIcon))"))
            }
        }
    }

    // MARK: - Apps

    private static func diffApps(live: [TapApp], current: [TapApp],
                                 into out: inout [TapDiffEntry]) {
        var liveByBundle: [String: TapApp] = [:]
        for app in live where liveByBundle[app.bundleID] == nil {
            liveByBundle[app.bundleID] = app
        }
        var currentBundles = Set<String>()
        for app in current {
            currentBundles.insert(app.bundleID)
            guard let before = liveByBundle[app.bundleID] else {
                out.append(TapDiffEntry(kind: .added,
                    text: "App added: \(app.name) \(app.version) (\(app.bundleID))"))
                continue
            }
            diffApp(before: before, after: app, into: &out)
        }
        for app in live where !currentBundles.contains(app.bundleID) {
            out.append(TapDiffEntry(kind: .removed,
                text: "App removed: \(app.name) \(app.version) (\(app.bundleID))"))
        }
    }

    private static func diffApp(before: TapApp, after: TapApp,
                                into out: inout [TapDiffEntry]) {
        let name = after.name.isEmpty ? after.bundleID : after.name
        func field(_ label: String, _ a: String, _ b: String) {
            if a != b {
                out.append(TapDiffEntry(kind: .changed,
                    text: "\(name): \(label) \(shown(a)) → \(shown(b))"))
            }
        }
        field("name", before.name, after.name)
        field("version", before.version, after.version)
        field("developer", before.developerName, after.developerName)
        field("subtitle", before.subtitle, after.subtitle)
        field("download URL", before.downloadURL, after.downloadURL)
        field("category", before.category, after.category)
        field("minimum iOS", before.minimumOSVersion, after.minimumOSVersion)
        if before.appDescription != after.appDescription {
            out.append(TapDiffEntry(kind: .changed,
                text: "\(name): description changed"))
        }
        if before.versionDescription != after.versionDescription {
            out.append(TapDiffEntry(kind: .changed,
                text: "\(name): version notes changed"))
        }
        if before.screenshots != after.screenshots {
            out.append(TapDiffEntry(kind: .changed,
                text: "\(name): screenshots \(before.screenshots.count) → \(after.screenshots.count)"))
        }
        if before.sizeBytes != after.sizeBytes {
            out.append(TapDiffEntry(kind: .changed,
                text: "\(name): size \(sizeText(before.sizeBytes)) → \(sizeText(after.sizeBytes))"))
        }
        let beforeIcon = before.iconURL
        let afterIcon = after.iconFileName != nil
            ? "(icon from this phone)" : after.iconURL
        if beforeIcon != afterIcon {
            out.append(TapDiffEntry(kind: .changed,
                text: "\(name): icon \(shown(beforeIcon)) → \(shown(afterIcon))"))
        }
        diffPayment(before: before, after: after, name: name, into: &out)
    }

    private static func diffPayment(before: TapApp, after: TapApp, name: String,
                                    into out: inout [TapDiffEntry]) {
        if before.paymentKind != after.paymentKind {
            out.append(TapDiffEntry(kind: .changed,
                text: "\(name): payment \(before.paymentKind.label) → \(after.paymentKind.label)"))
        }
        if before.price != after.price || before.currency != after.currency {
            out.append(TapDiffEntry(kind: .changed,
                text: "\(name): price \(before.priceText ?? "none") → \(after.priceText ?? "none")"))
        }
        if before.paymentURL != after.paymentURL {
            out.append(TapDiffEntry(kind: .changed,
                text: "\(name): checkout URL changed"))
        }
        if before.paymentVerificationURL != after.paymentVerificationURL {
            out.append(TapDiffEntry(kind: .changed,
                text: "\(name): unlock-code verification URL changed"))
        }
        if before.patreonURL != after.patreonURL {
            out.append(TapDiffEntry(kind: .changed,
                text: "\(name): Patreon URL changed"))
        }
        if before.patreonTiers != after.patreonTiers {
            out.append(TapDiffEntry(kind: .changed,
                text: "\(name): Patreon tiers \(before.patreonTiers.joined(separator: ", ")) → \(after.patreonTiers.joined(separator: ", "))"))
        }
    }

    // MARK: - Tweaks

    private static func diffTweaks(live: [TapTweak], current: [TapTweak],
                                   into out: inout [TapDiffEntry]) {
        var liveByBundle: [String: TapTweak] = [:]
        for tweak in live where liveByBundle[tweak.bundleID] == nil {
            liveByBundle[tweak.bundleID] = tweak
        }
        var currentBundles = Set<String>()
        for tweak in current {
            currentBundles.insert(tweak.bundleID)
            guard let before = liveByBundle[tweak.bundleID] else {
                out.append(TapDiffEntry(kind: .added,
                    text: "Tweak added: \(tweak.name) \(tweak.version) (\(tweak.bundleID))"))
                continue
            }
            let name = tweak.name.isEmpty ? tweak.bundleID : tweak.name
            if before.version != tweak.version {
                out.append(TapDiffEntry(kind: .changed,
                    text: "\(name) (tweak): version \(shown(before.version)) → \(shown(tweak.version))"))
            }
            if before.downloadURL != tweak.downloadURL {
                out.append(TapDiffEntry(kind: .changed,
                    text: "\(name) (tweak): download URL changed"))
            }
            if before.tweakDescription != tweak.tweakDescription {
                out.append(TapDiffEntry(kind: .changed,
                    text: "\(name) (tweak): description changed"))
            }
            if before.type != tweak.type {
                out.append(TapDiffEntry(kind: .changed,
                    text: "\(name) (tweak): type \(shown(before.type)) → \(shown(tweak.type))"))
            }
        }
        for tweak in live where !currentBundles.contains(tweak.bundleID) {
            out.append(TapDiffEntry(kind: .removed,
                text: "Tweak removed: \(tweak.name) \(tweak.version) (\(tweak.bundleID))"))
        }
    }

    // MARK: - Formatting

    private static func shown(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "(none)" }
        if trimmed.count > 60 {
            return "“\(trimmed.prefix(57))…”"
        }
        return "“\(trimmed)”"
    }

    private static func sizeText(_ bytes: Int64?) -> String {
        guard let bytes, bytes > 0 else { return "(none)" }
        return "\(bytes) bytes"
    }
}
