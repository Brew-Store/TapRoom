// TapIPAHostTest.swift
//
// Taproom v1.0.0 — IPA metadata + icon extraction from synthetic
// fixtures (make-ipa-fixtures.py, dir passed via TAP_FIXTURES).
// Compiles the real TapIPA + ZipArchive + ZipInflate + CZlib.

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

let fixturesDir = ProcessInfo.processInfo.environment["TAP_FIXTURES"] ?? ""
guard !fixturesDir.isEmpty else {
    print("TAP_FIXTURES not set — run via ./run-host-tests.sh")
    exit(2)
}
func fixture(_ name: String) -> URL {
    URL(fileURLWithPath: fixturesDir).appendingPathComponent(name)
}

let icon2x = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    + Data("ICON-2X-".utf8) + Data(repeating: 0x41, count: 100)
let iconPlain = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    + Data("ICON-PLAIN-".utf8) + Data(repeating: 0x43, count: 100)

// Normal deflated IPA.
let normal = TapIPA.read(from: fixture("normal.ipa"))
checkEqual("normal name", normal.displayName, "Fixture App")
checkEqual("normal bundleID", normal.bundleID, "com.example.fixture")
checkEqual("normal version", normal.version, "1.2.3")
checkEqual("normal minimum OS", normal.minimumOSVersion, "16.0")
check("normal size is the file size", normal.sizeBytes > 0)
checkEqual("normal icon is @2x bytes", normal.iconPNG, icon2x)
check("normal has no note", normal.note == nil)

// Stored .tipa, plain icon.
let stored = TapIPA.read(from: fixture("stored.tipa"))
checkEqual("stored name", stored.displayName, "Stored App")
checkEqual("stored bundleID", stored.bundleID, "com.example.stored")
checkEqual("stored version", stored.version, "2.0")
checkEqual("stored minimum OS", stored.minimumOSVersion, "17.0")
checkEqual("stored icon bytes", stored.iconPNG, iconPlain)

// Assets.car-only: metadata reads, icon nil, plain note.
let car = TapIPA.read(from: fixture("car-only.ipa"))
checkEqual("car name", car.displayName, "Car App")
checkEqual("car bundleID", car.bundleID, "com.example.car")
check("car icon nil", car.iconPNG == nil)
check("car note names Assets.car", car.note?.contains("Assets.car") == true)

// No icon, no car.
let bare = TapIPA.read(from: fixture("no-icon.ipa"))
checkEqual("bare name", bare.displayName, "Bare App")
check("bare icon nil", bare.iconPNG == nil)
check("bare note is plain", bare.note?.contains("No icon PNG") == true)

// CFBundleIconFiles custom name wins over AppIcon60x60.
let custom = TapIPA.read(from: fixture("custom-icon.ipa"))
checkEqual("custom icon from CFBundleIconFiles", custom.iconPNG, icon2x)

// Not a zip: nothing filled in, plain note, no crash.
let junk = TapIPA.read(from: fixture("not-a-zip.ipa"))
checkEqual("junk bundleID empty", junk.bundleID, "")
check("junk icon nil", junk.iconPNG == nil)
check("junk note plain", junk.note?.contains("could not read") == true)

// Zip without an .app.
let noApp = TapIPA.read(from: fixture("no-app.ipa"))
checkEqual("no-app bundleID empty", noApp.bundleID, "")
check("no-app note present", noApp.note != nil)

// Missing file: no crash.
let missing = TapIPA.read(from: fixture("does-not-exist.ipa"))
checkEqual("missing bundleID empty", missing.bundleID, "")
check("missing note present", missing.note != nil)

print("TapIPAHostTest: \(passed)/\(total) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
