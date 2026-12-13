// TapPerfHostTest.swift
//
// TapRoom v1.0.6 — performance pass equivalence. The caches and
// precomputed models must decide exactly what the uncached code
// decided: preview row models vs the per-render rules, search
// over precomputed fields vs filteredApps/filteredTweaks, the
// publish snapshot vs direct validation/generation, tolerant
// decoding after the single-decode rewrite, single-pass save
// format + damaged-record preservation + generation guard,
// cached formatters. Plus a 300-app timing smoke print (the
// numbers are reported, not asserted — host speed varies).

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

func makeProject(apps n: Int = 300, tweaks m: Int = 50) -> TapProject {
    var p = TapProject(title: "Huge Source", subtitle: "sub",
                       identifier: "com.example.huge",
                       publishedURL: "https://raw.githubusercontent.com/x/y/main/source.json",
                       createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                       modifiedAt: Date(timeIntervalSince1970: 1_700_000_000))
    let desc = String(repeating: "A fairly long description of this app. ", count: 8)
    for i in 0..<n {
        var a = TapApp(name: "App Number \(i)", bundleID: "com.example.app\(i)",
                       developerName: "Developer \(i % 40)", subtitle: "Tagline \(i)",
                       version: "1.\(i % 20).\(i % 7)",
                       versionDate: Date(timeIntervalSince1970: 1_700_000_000),
                       versionDescription: "Notes \(i) " + desc,
                       appDescription: desc,
                       downloadURL: "https://example.com/releases/app\(i).ipa",
                       iconURL: "https://example.com/icons/app\(i).png",
                       screenshots: (0..<4).map { "https://example.com/shots/app\(i)-\($0).png" },
                       category: ["Utilities", "Games", "Music", "Photo"][i % 4],
                       sizeBytes: 12_000_000 + Int64(i), minimumOSVersion: "17.0")
        switch i % 5 {
        case 1: a.paymentKind = .url; a.price = 2.99; a.paymentURL = "https://buy.example.com/\(i)"
        case 2: a.paymentKind = .patreon; a.price = 3
            a.patreonURL = "https://www.patreon.com/dev\(i)"; a.patreonTiers = ["Pro"]
        case 3: a.paymentKind = .inApp; a.price = 4.99
            a.paymentURL = "https://buy.example.com/\(i)"
            a.paymentVerificationURL = "https://example.com/verify"
        default: break
        }
        a.extraFields = ["news": .string("x"), "rating": .number(4.5)]
        p.apps.append(a)
    }
    // Edge rows: empty name, broken download URL, stray price.
    p.apps.append(TapApp(name: "", bundleID: "com.example.noname", version: "1.0",
                         downloadURL: "not a url"))
    var stray = TapApp(name: "Stray Price", bundleID: "com.example.stray",
                       version: "2.0", downloadURL: "https://example.com/s.ipa")
    stray.price = 9.99
    p.apps.append(stray)
    for i in 0..<m {
        p.tweaks.append(TapTweak(name: "Tweak \(i)", bundleID: "com.example.tweak\(i)",
                                 version: "1.0",
                                 downloadURL: "https://example.com/t\(i).dylib",
                                 tweakDescription: desc, type: "dylib",
                                 category: "Utilities"))
    }
    p.tweaks.append(TapTweak(name: "", bundleID: "com.example.notweak"))
    return p
}

let project = makeProject()
let base = URL(string: project.publishedURL)

// MARK: - Preview row models == per-render rules

let appRows = TapPreviewRules.appRows(project.apps, base: base)
check("app rows: count", appRows.count == project.apps.count)
check("app rows: names/labels/disabled match rules",
      zip(appRows, project.apps).allSatisfy { row, app in
          row.displayName == TapPreviewRules.appDisplayName(app)
              && row.buttonLabel == TapPreviewRules.buttonLabel(app)
              && row.downloadDisabled
                  == (TapPreviewRules.downloadURL(app.downloadURL, base: base) == nil)
              && row.developerName == app.developerName
              && row.version == app.version
      })
let tweakRows = TapPreviewRules.tweakRows(project.tweaks, base: base)
check("tweak rows: names/badges/download match rules",
      zip(tweakRows, project.tweaks).allSatisfy { row, tweak in
          row.displayName == TapPreviewRules.tweakDisplayName(tweak)
              && row.badge == TapPreviewRules.tweakBadge(tweak, base: base)
              && row.hasDownload
                  == (TapPreviewRules.downloadURL(tweak.downloadURL, base: base) != nil)
      })

for query in ["", "  ", "app number 2", "DEVELOPER 3", "games",
              "no such thing", "tweak 1", "utilities"] {
    check("search apps '\(query)' matches filteredApps",
          TapPreviewRules.filteredAppRows(appRows, search: query).map { $0.id }
              == TapPreviewRules.filteredApps(project.apps, search: query).map { $0.id })
    check("search tweaks '\(query)' matches filteredTweaks",
          TapPreviewRules.filteredTweakRows(tweakRows, search: query).map { $0.id }
              == TapPreviewRules.filteredTweaks(project.tweaks, search: query).map { $0.id })
}

// Row equality ignores non-rendered fields, catches rendered ones.
var edited = project.apps[0]
edited.appDescription = "changed description only"
let rowA = TapPreviewRules.appRows([project.apps[0]], base: base)[0]
let rowB = TapPreviewRules.appRows([edited], base: base)[0]
check("row equality: description-only edit is equal", rowA == rowB)
edited.name = "Renamed"
let rowC = TapPreviewRules.appRows([edited], base: base)[0]
check("row equality: rename is not equal", rowA != rowC)

// MARK: - Publish snapshot == direct computation

let snapshot = TapPublishSnapshot.make(project: project)
check("snapshot issues match validate",
      snapshot.issues == TapValidation.validate(project: project))
check("snapshot errors match",
      snapshot.errors == TapValidation.errors(in: snapshot.issues))
check("snapshot export matches generate",
      snapshot.exportData == TapSourceJSON.generate(project: project))
check("snapshot hasLocalIcons false", snapshot.hasLocalIcons == false)
var iconProject = project
iconProject.apps[0].iconFileName = "abc.png"
check("snapshot hasLocalIcons true",
      TapPublishSnapshot.make(project: iconProject).hasLocalIcons == true)
check("fingerprint stable for same project",
      TapPublishSnapshot.fingerprint(project: project)
          == TapPublishSnapshot.fingerprint(project: project))
var touched = project
touched.modifiedAt = project.modifiedAt.addingTimeInterval(1)
check("fingerprint changes on modifiedAt (edit stamp)",
      TapPublishSnapshot.fingerprint(project: touched)
          != TapPublishSnapshot.fingerprint(project: project))
var grew = project
grew.apps.append(TapApp())
check("fingerprint changes on app count",
      TapPublishSnapshot.fingerprint(project: grew)
          != TapPublishSnapshot.fingerprint(project: project))

// MARK: - Cached formatters keep exact output

var paid = TapApp(name: "P", bundleID: "com.example.p", version: "1",
                  downloadURL: "https://example.com/p.ipa")
paid.paymentKind = .url; paid.price = 2.99
check("priceText USD", paid.priceText == "$2.99")
check("priceText repeat (cache hit)", paid.priceText == "$2.99")
paid.currency = "EUR"
check("priceText EUR differs by currency", paid.priceText != "$2.99"
      && (paid.priceText?.contains("2.99") ?? false))
paid.currency = "USD"; paid.paymentKind = .patreon
check("priceText patreon /mo", paid.priceText == "$2.99/mo")
let date = Date(timeIntervalSince1970: 1_700_000_000)
check("TapDates round-trip",
      TapDates.parse(TapDates.string(from: date)) == date)
check("TapDates fractional parse",
      TapDates.parse("2023-11-14T22:13:20.500Z") != nil)
check("TapDates date-only parse", TapDates.parse("2023-11-14") != nil)
check("TapDates junk nil", TapDates.parse("junk") == nil)

// MARK: - Tolerant decoding semantics (single-decode rewrite)

let weirdJSON = """
[{"id":"w1","title":42,"subtitle":true,"identifier":"com.example.w",
  "apps":[{"id":"a1","name":7,"bundleID":"com.example.a","version":1.5,
           "sizeBytes":"12345","price":"2.99","screenshots":"one.png",
           "patreonTiers":[1,"Pro",true],"versionDate":1700000000,
           "paymentKind":"patreon","extraFields":{"k":1}},
          {"id":"a2","name":"B","bundleID":"com.example.b","version":"1",
           "sizeBytes":999.9,"screenshots":[1,"two.png",false],
           "versionDate":"2023-11-14"}],
  "tweaks":[],"createdAt":"2023-01-01T00:00:00Z",
  "modifiedAt":"2023-01-02T00:00:00Z"}]
"""
let weirdDir = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("tap-perf-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: weirdDir, withIntermediateDirectories: true)
try! weirdJSON.write(to: weirdDir.appendingPathComponent("projects.json"),
                     atomically: true, encoding: .utf8)
let weirdStore = TapStore(baseURL: weirdDir)
let weird = weirdStore.load()
check("decode: project loads", weird.projects.count == 1 && weird.damaged.isEmpty)
if let wp = weird.projects.first, wp.apps.count == 2 {
    check("decode: number title -> \"42\"", wp.title == "42")
    check("decode: bool subtitle -> \"true\"", wp.subtitle == "true")
    check("decode: number name -> \"7\"", wp.apps[0].name == "7")
    check("decode: number version -> \"1.5\"", wp.apps[0].version == "1.5")
    check("decode: string sizeBytes", wp.apps[0].sizeBytes == 12345)
    check("decode: string price", wp.apps[0].price == 2.99)
    check("decode: single screenshot string", wp.apps[0].screenshots == ["one.png"])
    check("decode: mixed tiers keep strings", wp.apps[0].patreonTiers == ["Pro"])
    check("decode: epoch versionDate",
          wp.apps[0].versionDate == Date(timeIntervalSince1970: 1_700_000_000))
    check("decode: double sizeBytes truncates", wp.apps[1].sizeBytes == 999)
    check("decode: mixed screenshots keep strings",
          wp.apps[1].screenshots == ["two.png"])
    check("decode: date-only versionDate", wp.apps[1].versionDate != nil)
} else {
    check("decode: shape", false)
}

// MARK: - Single-pass save: format, damaged, generation guard

let saveDir = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("tap-perf-save-\(UUID().uuidString)")
let saveStore = TapStore(baseURL: saveDir)
let damaged = TapDamagedRecord(id: "d1", rawJSON: "{\"id\":\"d1\",\"bogus\":[1,2]}",
                               reason: "test")
let contents = TapStoreContents(projects: [project], damaged: [damaged])
check("save: ok", saveStore.save(contents, generation: 5) == nil)
let reloaded = saveStore.load()
check("save/load round-trip apps", reloaded.projects.first?.apps.count == project.apps.count)
check("save/load round-trip project equal", reloaded.projects.first == project)
let savedText = (try? String(contentsOf: saveStore.projectsFileURL,
                             encoding: .utf8)) ?? ""
check("damaged object bytes verbatim in file",
      savedText.contains("{\"id\":\"d1\",\"bogus\":[1,2]}"))
// A non-object damaged record reloads as damaged, verbatim.
let stringDamaged = TapDamagedRecord(id: "record-1",
                                     rawJSON: "this is not a project",
                                     reason: "test")
_ = saveStore.save(TapStoreContents(projects: [project],
                                    damaged: [stringDamaged]),
                   generation: 5)
let stringReloaded = saveStore.load()
check("string damaged preserved verbatim",
      stringReloaded.damaged.first?.rawJSON == "this is not a project")
check("saved file is a JSON array",
      (try? JSONSerialization.jsonObject(
          with: Data(savedText.utf8))) is [Any])

// Stale generation must not overwrite newer data.
var newer = project
newer.title = "Newer Title"
check("save newer gen ok",
      saveStore.save(TapStoreContents(projects: [newer]), generation: 6) == nil)
check("stale gen dropped (returns nil)",
      saveStore.save(TapStoreContents(projects: [project]), generation: 3) == nil)
check("stale gen did not overwrite",
      saveStore.load().projects.first?.title == "Newer Title")
check("generation 0 always writes",
      saveStore.save(TapStoreContents(projects: [project])) == nil
          && saveStore.load().projects.first?.title == "Huge Source")

// Non-object damaged record kept as string, still visible.
let oddDamaged = TapDamagedRecord(id: "d2", rawJSON: "not json at all",
                                  reason: "test")
_ = saveStore.save(TapStoreContents(projects: [], damaged: [oddDamaged]))
let oddReloaded = saveStore.load()
check("non-object damaged kept visible", oddReloaded.damaged.count == 1)

// Whole-file damaged still blocks save.
let whole = TapDamagedRecord(id: "whole-file", rawJSON: "garbage", reason: "test")
check("whole-file blocks save",
      saveStore.save(TapStoreContents(projects: [project], damaged: [whole])) != nil)

// MARK: - Timing smoke (reported, not asserted)

func timeIt(_ label: String, _ body: () -> Int) {
    _ = body()
    let t0 = Date()
    var sink = 0
    for _ in 0..<20 { sink += body() }
    let ms = Date().timeIntervalSince(t0) * 1000 / 20
    print(String(format: "perf %-28s %8.3f ms/op (sink %d)", label, ms, sink))
}
timeIt("validate 302 apps") { TapValidation.validate(project: project).count }
timeIt("snapshot make") { TapPublishSnapshot.make(project: project).exportData.count }
timeIt("appRows build x302") { TapPreviewRules.appRows(project.apps, base: base).count }
timeIt("search rows") {
    TapPreviewRules.filteredAppRows(appRows, search: "app number 2").count
}
timeIt("buttonText x302") { project.apps.reduce(0) { $0 + $1.buttonText.count } }
let benchStore = TapStore(baseURL: saveDir)
timeIt("store save 302 apps") {
    benchStore.save(TapStoreContents(projects: [project])) == nil ? 1 : 0
}
timeIt("store load 302 apps") { benchStore.load().projects.first?.apps.count ?? 0 }

print("TapPerfHostTest: \(passed)/\(total) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
