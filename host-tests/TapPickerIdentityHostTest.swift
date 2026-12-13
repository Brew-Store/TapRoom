// TapPickerIdentityHostTest.swift
//
// Taproom v1.0.1 — the host-identity decision rule for the
// compiled-in file-picker fix (ported from BrewStore's
// BrewPickerIdentity test). Foundation only. The ObjC in
// FilePickerFix/HostIdentityFix.m implements this same rule;
// this test is the spec.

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

let bundle = "com.speakthepeak.taproom"

// Re-signed with an explicit profile whose app ID differs from
// the bundle ID: rewrite to the signed app ID.
check("explicit profile mismatch rewrites",
      TapPickerIdentity.correctedHostIdentifier(
        bundleID: bundle,
        applicationIdentifier: "ABCDE12345.com.example.taproom")
        == "com.example.taproom")

// Correctly signed (app ID == bundle ID): do nothing.
check("matching app ID does nothing",
      TapPickerIdentity.correctedHostIdentifier(
        bundleID: bundle,
        applicationIdentifier: "ABCDE12345.\(bundle)") == nil)

// Wildcard profile: do nothing.
check("wildcard does nothing",
      TapPickerIdentity.correctedHostIdentifier(
        bundleID: bundle,
        applicationIdentifier: "ABCDE12345.*") == nil)
check("partial wildcard does nothing",
      TapPickerIdentity.correctedHostIdentifier(
        bundleID: bundle,
        applicationIdentifier: "ABCDE12345.com.example.*") == nil)

// Missing / malformed entitlement: do nothing.
check("missing entitlement does nothing",
      TapPickerIdentity.correctedHostIdentifier(
        bundleID: bundle, applicationIdentifier: nil) == nil)
check("empty entitlement does nothing",
      TapPickerIdentity.correctedHostIdentifier(
        bundleID: bundle, applicationIdentifier: "") == nil)
check("no team separator does nothing",
      TapPickerIdentity.correctedHostIdentifier(
        bundleID: bundle, applicationIdentifier: "nodots") == nil)
check("empty app ID does nothing",
      TapPickerIdentity.correctedHostIdentifier(
        bundleID: bundle, applicationIdentifier: "ABCDE12345.") == nil)

print("TapPickerIdentityHostTest: \(passed)/\(total) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
