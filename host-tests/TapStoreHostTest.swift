// TapStoreHostTest.swift
//
// Taproom v1.0.0 — project persistence: round-trip, damaged
// records preserved (never silently dropped), tolerant decoding.
// Foundation only. Uses a temp directory.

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
func checkEqual<T: Equatable>(_ label: String, _ actual: T, _ expected: T) {
    total += 1
    if actual == expected { passed += 1 } else {
        failed += 1
        print("FAIL: \(label) — expected \(expected), got \(actual)")
    }
}

let base = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("taproom-store-test-\(UUID().uuidString)",
                            isDirectory: true)
let store = TapStore(baseURL: base)
defer { try? FileManager.default.removeItem(at: base) }

// Empty store loads empty, no damaged.
let empty = store.load()
check("empty store: no projects", empty.projects.isEmpty)
check("empty store: no damaged", empty.damaged.isEmpty)

// Round-trip a full project.
var app = TapApp()
app.name = "Round Trip"
app.bundleID = "com.example.roundtrip"
app.version = "1.0"
app.versionDate = TapDates.parse("2026-12-01T00:00:00Z")
app.downloadURL = "https://example.com/rt.ipa"
app.paymentKind = .patreon
app.price = 3
app.currency = "EUR"
app.patreonURL = "https://www.patreon.com/rt"
app.patreonTiers = ["Gold"]
app.extraFields = ["custom": .object(["nested": .array([.number(1), .string("two")])])]
var project = TapProject()
project.title = "Round Trip Repo"
project.identifier = "com.example.roundtriprepo"
project.apps = [app]
project.extraRootFields = ["news": .array([.object(["title": .string("Hi")])])]

check("save succeeds", store.save(TapStoreContents(projects: [project])) == nil)
let loaded = store.load()
checkEqual("one project loads", loaded.projects.count, 1)
check("no damaged after clean save", loaded.damaged.isEmpty)
if let back = loaded.projects.first {
    checkEqual("title round-trips", back.title, "Round Trip Repo")
    checkEqual("app payment kind round-trips",
               back.apps.first?.paymentKind, .patreon)
    checkEqual("app tiers round-trip", back.apps.first?.patreonTiers, ["Gold"])
    checkEqual("app version date round-trips",
               back.apps.first?.versionDate, app.versionDate)
    check("app extra fields round-trip",
          back.apps.first?.extraFields["custom"] != nil)
    check("root extra fields round-trip", back.extraRootFields["news"] != nil)
}

// Damaged record: preserved verbatim across load + save.
let damagedJSON = """
[
  {"id": "good-1", "title": "Good", "identifier": "com.example.good",
   "apps": [], "tweaks": []},
  "this is not a project",
  {"id": "odd-1", "title": 42, "identifier": "com.example.odd",
   "apps": [{"name": "Odd App", "bundleID": "com.example.oddapp",
             "version": 1.5, "sizeBytes": "12345",
             "paymentKind": "banana", "price": "2.99"}],
   "tweaks": []}
]
"""
try! damagedJSON.write(to: store.projectsFileURL, atomically: true,
                       encoding: .utf8)
let withDamaged = store.load()
checkEqual("good + tolerant records load as projects",
           withDamaged.projects.count, 2)
checkEqual("one damaged record", withDamaged.damaged.count, 1)
checkEqual("damaged record keeps raw text",
           withDamaged.damaged.first?.rawJSON, "this is not a project")
// Tolerant field coercion inside the odd record.
let odd = withDamaged.projects.first { $0.id == "odd-1" }
checkEqual("numeric title coerces", odd?.title, "42")
checkEqual("numeric version coerces", odd?.apps.first?.version, "1.5")
checkEqual("string size coerces", odd?.apps.first?.sizeBytes, 12345)
checkEqual("unknown payment kind degrades to free",
           odd?.apps.first?.paymentKind, .free)
checkEqual("string price coerces", odd?.apps.first?.price, 2.99)

// Saving must not drop the damaged record.
check("save with damaged succeeds", store.save(withDamaged) == nil)
let reloaded = store.load()
checkEqual("projects survive save", reloaded.projects.count, 2)
checkEqual("damaged record survives save", reloaded.damaged.count, 1)
checkEqual("damaged raw text survives save",
           reloaded.damaged.first?.rawJSON, "this is not a project")

// Whole-file damage: reported, and save refuses to overwrite.
try! "}{ not json at all".write(to: store.projectsFileURL, atomically: true,
                                encoding: .utf8)
let whole = store.load()
checkEqual("whole-file damage: no projects", whole.projects.count, 0)
checkEqual("whole-file damage: one damaged record", whole.damaged.count, 1)
let refusal = store.save(whole)
check("save refuses to overwrite unreadable file", refusal != nil)
let stillThere = try! String(contentsOf: store.projectsFileURL, encoding: .utf8)
checkEqual("unreadable file untouched", stillThere, "}{ not json at all")

// Icons: save / load / delete, path escape refused.
let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
let iconName = store.saveIcon(png)
check("icon saves", iconName != nil)
if let iconName {
    checkEqual("icon bytes round-trip", store.iconData(fileName: iconName), png)
    store.deleteIcon(fileName: iconName)
    check("icon deleted", store.iconData(fileName: iconName) == nil)
}
check("icon path escape refused", store.iconData(fileName: "../projects.json") == nil)

// v1.0.2 rename: Documents/Taproom -> Documents/TapRoom, in place.
let docs = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("taproom-migrate-test-\(UUID().uuidString)",
                            isDirectory: true)
defer { try? FileManager.default.removeItem(at: docs) }
let oldFolder = docs.appendingPathComponent("Taproom", isDirectory: true)
try! FileManager.default.createDirectory(
    at: oldFolder, withIntermediateDirectories: true)
try! "[]".write(to: oldFolder.appendingPathComponent("projects.json"),
                atomically: true, encoding: .utf8)
let migrated = TapStore.migratedBaseURL(documents: docs)
checkEqual("rename: base is TapRoom", migrated.lastPathComponent, "TapRoom")
check("rename: projects.json carried over",
      FileManager.default.fileExists(
        atPath: migrated.appendingPathComponent("projects.json").path))
let entriesAfter = try! FileManager.default.contentsOfDirectory(atPath: docs.path)
checkEqual("rename: only TapRoom folder remains", entriesAfter, ["TapRoom"])
// Already renamed: stable. No folder at all: TapRoom path, nothing created.
checkEqual("rename: second run stable",
           TapStore.migratedBaseURL(documents: docs).lastPathComponent, "TapRoom")
let emptyDocs = docs.appendingPathComponent("empty", isDirectory: true)
try! FileManager.default.createDirectory(
    at: emptyDocs, withIntermediateDirectories: true)
checkEqual("rename: fresh install uses TapRoom",
           TapStore.migratedBaseURL(documents: emptyDocs).lastPathComponent,
           "TapRoom")

print("TapStoreHostTest: \(passed)/\(total) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
