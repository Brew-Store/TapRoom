// TapDiffHostTest.swift
//
// Taproom v1.0.0 — diff before republish. Foundation only.

import Foundation

var passed = 0
var failed = 0
var total = 0

func check(_ label: String, _ condition: @autoclosure () -> Bool) {
    total += 1
    if condition() { passed += 1 } else {
        failed += 1
        print("FAIL: \(label)")
    }
}

func makeApp(_ bundleID: String, version: String = "1.0") -> TapApp {
    var app = TapApp()
    app.name = bundleID
    app.bundleID = bundleID
    app.version = version
    app.downloadURL = "https://example.com/\(bundleID)-\(version).ipa"
    return app
}

func makeProject(apps: [TapApp], tweaks: [TapTweak] = []) -> TapProject {
    var project = TapProject()
    project.title = "Repo"
    project.identifier = "com.example.repo"
    project.apps = apps
    project.tweaks = tweaks
    return project
}

// Identical projects diff to nothing.
let same = makeProject(apps: [makeApp("com.example.a")])
check("identical projects: empty diff",
      TapDiff.diff(live: same, current: same).isEmpty)

// Added / removed apps.
let live = makeProject(apps: [makeApp("com.example.a"),
                              makeApp("com.example.b")])
let current = makeProject(apps: [makeApp("com.example.a"),
                                 makeApp("com.example.c")])
let entries = TapDiff.diff(live: live, current: current)
check("added app reported",
      entries.contains { $0.kind == .added && $0.text.contains("com.example.c") })
check("removed app reported",
      entries.contains { $0.kind == .removed && $0.text.contains("com.example.b") })
check("unchanged app not reported",
      !entries.contains { $0.text.contains("com.example.a") })

// Version bump reads as a change, not add+remove.
let bumped = makeProject(apps: [makeApp("com.example.a", version: "2.0")])
let bumpEntries = TapDiff.diff(
    live: makeProject(apps: [makeApp("com.example.a", version: "1.0")]),
    current: bumped)
check("version bump is a change",
      bumpEntries.contains {
          $0.kind == .changed && $0.text.contains("version")
              && $0.text.contains("1.0") && $0.text.contains("2.0")
      })
check("version bump is not add/remove",
      !bumpEntries.contains { $0.kind == .added || $0.kind == .removed })

// Price + payment changes.
var paidBefore = makeApp("com.example.paid")
paidBefore.paymentKind = .url
paidBefore.price = 2.99
paidBefore.paymentURL = "https://example.com/checkout"
var paidAfter = paidBefore
paidAfter.price = 3.99
let priceEntries = TapDiff.diff(live: makeProject(apps: [paidBefore]),
                                current: makeProject(apps: [paidAfter]))
check("price change reported with amounts",
      priceEntries.contains {
          $0.text.contains("price") && $0.text.contains("$2.99")
              && $0.text.contains("$3.99")
      })

var freeAfter = paidBefore
freeAfter.paymentKind = .free
freeAfter.price = nil
let kindEntries = TapDiff.diff(live: makeProject(apps: [paidBefore]),
                               current: makeProject(apps: [freeAfter]))
check("payment kind change reported",
      kindEntries.contains { $0.text.contains("payment") })

// Source field changes.
var renamed = same
renamed.title = "New Name"
renamed.subtitle = "New subtitle"
let sourceEntries = TapDiff.diff(live: same, current: renamed)
check("source name change reported",
      sourceEntries.contains { $0.kind == .source && $0.text.contains("New Name") })
check("source subtitle change reported",
      sourceEntries.contains { $0.kind == .source && $0.text.contains("subtitle") })

// Description / screenshots changes are summarised, not dumped.
var described = makeApp("com.example.a")
described.appDescription = "A very long description that should not be dumped in full into the diff output at all."
described.screenshots = ["https://example.com/1.png", "https://example.com/2.png"]
let descEntries = TapDiff.diff(live: same,
                               current: makeProject(apps: [described]))
check("description change summarised",
      descEntries.contains { $0.text.contains("description changed") })
check("screenshot count change reported",
      descEntries.contains { $0.text.contains("screenshots 0 → 2") })

// Tweaks added / removed / changed.
var tweak = TapTweak()
tweak.name = "T"
tweak.bundleID = "com.example.t"
tweak.version = "1.0"
tweak.downloadURL = "https://example.com/t.dylib"
let tweakLive = makeProject(apps: [], tweaks: [tweak])
var tweak2 = tweak
tweak2.version = "1.1"
let tweakEntries = TapDiff.diff(live: tweakLive,
                                current: makeProject(apps: [], tweaks: [tweak2]))
check("tweak version change reported",
      tweakEntries.contains { $0.text.contains("(tweak): version") })
let tweakGone = TapDiff.diff(live: tweakLive, current: makeProject(apps: []))
check("tweak removal reported",
      tweakGone.contains { $0.kind == .removed && $0.text.contains("com.example.t") })

print("TapDiffHostTest: \(passed)/\(total) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
