// TapPerf.swift
//
// TapRoom v1.0.6 — performance pass for huge sources (200+
// apps). Foundation only, host-testable.
//
// What actually scaled badly, measured on host with a synthetic
// 300-app / 50-tweak project before this pass:
//   - store.save ~2.0 s (triple serialisation, main thread)
//   - source.json generate ~1.3 s, re-run on EVERY PublishView
//     render via the exportFileURL computed property
//   - validate ~126 ms, re-run several times per PublishView
//     render via computed properties
//   - preview row rules ~37 ms and editor buttonText ~31 ms
//     per render pass over 300 rows (NumberFormatter creation
//     per paid row, URL re-resolution per row)
//   - every icon row re-read its file from disk and decoded it
//     full-size on every render (TapAppState.iconImage)
//   - every keystroke in an editor republished the whole
//     project list, re-rendering the 200-row list underneath
//
// This file holds the cacheable bundles the views now compute
// once per project change (off the main thread, debounced)
// instead of per render. Row models live in TapPreviewRules;
// icon thumbnail caching lives in TapAppState; save is
// single-pass in TapStore. Behaviour and layout are unchanged.

import Foundation

/// Everything PublishView needs that is expensive at 300 apps:
/// validation issues, the error subset, the local-icon scan,
/// and the generated export JSON. Computed once per project
/// fingerprint, off-main, instead of several times per render.
struct TapPublishSnapshot: Equatable, Sendable {
    var fingerprint: String
    var issues: [TapIssue]
    var errors: [TapIssue]
    var hasLocalIcons: Bool
    var exportData: Data

    /// Identity of the project state a snapshot was made from.
    /// Every edit path goes through TapAppState.projectBinding,
    /// which stamps modifiedAt, so id + modifiedAt + counts
    /// changes exactly when the authored content does. (Typing
    /// in the GitHub owner/repo fields also stamps it; the
    /// view debounces, so that costs one off-main recompute
    /// after a pause, not one per keystroke on the main thread.)
    static func fingerprint(project: TapProject) -> String {
        "\(project.id)|\(project.modifiedAt.timeIntervalSince1970)"
            + "|\(project.apps.count)|\(project.tweaks.count)"
    }

    static func make(project: TapProject) -> TapPublishSnapshot {
        let issues = TapValidation.validate(project: project)
        return TapPublishSnapshot(
            fingerprint: fingerprint(project: project),
            issues: issues,
            errors: TapValidation.errors(in: issues),
            hasLocalIcons: project.iconFileName != nil
                || project.apps.contains { $0.iconFileName != nil }
                || project.tweaks.contains { $0.iconFileName != nil },
            exportData: TapSourceJSON.generate(project: project))
    }
}
