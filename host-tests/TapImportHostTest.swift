// TapImportHostTest.swift
//
// Taproom v1.0.0 — import existing sources (native, AltStore-
// family, ESign array), unknown-field preservation, plain notes.
// Foundation only.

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

// MARK: - BrewStore native fixture

let nativeJSON = """
{
  "bruStoreVersion": 1,
  "name": "Native Repo",
  "identifier": "com.example.native",
  "subtitle": "Native subtitle",
  "iconURL": "https://example.com/native.png",
  "apps": [
    {
      "name": "Native App",
      "bundleID": "com.example.nativeapp",
      "version": "1.0",
      "versionDate": "2026-12-01T00:00:00Z",
      "versionDescription": "Notes.",
      "localizedDescription": "Long description.",
      "downloadURL": "https://example.com/nativeapp.ipa",
      "price": 2.99,
      "currency": "USD",
      "paymentType": "url",
      "paymentURL": "https://buy.stripe.com/test_1",
      "paymentVerificationURL": "https://example.com/verify"
    }
  ],
  "tweaks": [
    {
      "name": "Native Tweak",
      "bundleID": "com.example.nativetweak",
      "version": "0.5",
      "downloadURL": "https://example.com/tweak.deb",
      "description": "Tweak desc.",
      "type": "deb"
    }
  ]
}
"""
let native = TapImport.parse(data: Data(nativeJSON.utf8),
                             sourceURL: "https://example.com/native.json")
check("native imports", native != nil)
checkEqual("native format name", native?.formatName, "BrewStore")
checkEqual("native title", native?.project.title, "Native Repo")
checkEqual("native identifier", native?.project.identifier, "com.example.native")
checkEqual("native publishedURL", native?.project.publishedURL,
           "https://example.com/native.json")
checkEqual("native app count", native?.project.apps.count, 1)
checkEqual("native tweak count", native?.project.tweaks.count, 1)
if let app = native?.project.apps.first {
    checkEqual("native app payment kind", app.paymentKind, .url)
    checkEqual("native app price", app.price, 2.99)
    checkEqual("native app verification URL", app.paymentVerificationURL,
               "https://example.com/verify")
    checkEqual("native app description", app.appDescription, "Long description.")
    checkEqual("native app version notes", app.versionDescription, "Notes.")
}
checkEqual("native tweak type", native?.project.tweaks.first?.type, "deb")

// MARK: - AltStore-family fixture (versions, patreon, news, extras)

let altJSON = """
{
  "name": "Alt Repo",
  "identifier": "com.example.alt",
  "subtitle": "Alt subtitle",
  "website": "https://example.com/alt",
  "tintColor": "#123456",
  "patreonURL": "https://www.patreon.com/altcreator",
  "news": [{"title": "Hello", "identifier": "hello", "date": "2026-12-01"}],
  "featuredApps": ["com.example.altapp"],
  "apps": [
    {
      "name": "Alt App",
      "bundleIdentifier": "com.example.altapp",
      "developerName": "Alt Dev",
      "subtitle": "Alt app subtitle",
      "localizedDescription": "Alt long description.",
      "iconURL": "https://example.com/altapp.png",
      "screenshots": [
        {"imageURL": "https://example.com/shot1.png", "width": 1179, "height": 2556},
        "https://example.com/shot2.png"
      ],
      "appPermissions": {"entitlements": ["com.apple.developer.networking.wifi-info"]},
      "versions": [
        {
          "version": "2.0",
          "date": "2026-12-02T00:00:00Z",
          "localizedDescription": "Version two notes.",
          "downloadURL": "https://example.com/altapp-2.0.ipa",
          "size": 22222,
          "minOSVersion": "17.0"
        },
        {
          "version": "1.0",
          "date": "2026-11-01T00:00:00Z",
          "downloadURL": "https://example.com/altapp-1.0.ipa",
          "size": 11111
        }
      ],
      "patreon": {"pledge": 5, "currency": "USD", "tiers": ["Gold"]}
    },
    {
      "name": "Grouped Shots",
      "bundleIdentifier": "com.example.grouped",
      "version": "1.0",
      "downloadURL": "https://example.com/grouped.ipa",
      "screenshots": {
        "iphone": ["https://example.com/iphone1.png"],
        "ipad": ["https://example.com/ipad1.png"]
      }
    }
  ]
}
"""
let alt = TapImport.parse(
    data: Data(altJSON.utf8),
    sourceURL: "https://raw.githubusercontent.com/someowner/alt-repo/main/source.json")
check("alt imports", alt != nil)
checkEqual("alt format name", alt?.formatName, "AltStore-family")
checkEqual("alt website", alt?.project.websiteURL, "https://example.com/alt")
checkEqual("alt tint", alt?.project.tintColorHex, "#123456")
checkEqual("alt github owner from raw URL", alt?.project.gitHubOwner, "someowner")
checkEqual("alt github repo from raw URL", alt?.project.gitHubRepo, "alt-repo")
check("alt news preserved", alt?.project.extraRootFields["news"] != nil)
check("alt featuredApps preserved",
      alt?.project.extraRootFields["featuredApps"] != nil)
check("alt notes mention preserved fields",
      alt?.notes.contains { $0.contains("news") } == true)

if let app = alt?.project.apps.first {
    checkEqual("alt app bundleID from bundleIdentifier",
               app.bundleID, "com.example.altapp")
    checkEqual("alt app version from versions[0]", app.version, "2.0")
    checkEqual("alt app download from versions[0]", app.downloadURL,
               "https://example.com/altapp-2.0.ipa")
    checkEqual("alt app size from versions[0]", app.sizeBytes, 22222)
    checkEqual("alt app minOS from versions[0]", app.minimumOSVersion, "17.0")
    checkEqual("alt app description", app.appDescription, "Alt long description.")
    checkEqual("alt app screenshots flattened", app.screenshots,
               ["https://example.com/shot1.png", "https://example.com/shot2.png"])
    checkEqual("alt app payment kind patreon", app.paymentKind, .patreon)
    checkEqual("alt app pledge", app.price, 5)
    checkEqual("alt app tiers", app.patreonTiers, ["Gold"])
    checkEqual("alt app patreon URL from source fallback", app.patreonURL,
               "https://www.patreon.com/altcreator")
    checkEqual("alt older versions preserved", app.olderVersions.count, 1)
    check("alt appPermissions preserved", app.extraFields["appPermissions"] != nil)
}
check("alt notes mention older versions",
      alt?.notes.contains { $0.contains("older version") } == true)
check("alt notes mention screenshot sizes",
      alt?.notes.contains { $0.contains("width/height") } == true)
if let grouped = alt?.project.apps.last {
    checkEqual("grouped screenshots flattened iphone-first", grouped.screenshots,
               ["https://example.com/iphone1.png", "https://example.com/ipad1.png"])
}
check("alt notes mention screenshot grouping",
      alt?.notes.contains { $0.contains("iPhone/iPad groups") } == true)

// Re-export keeps preserved fields and older versions.
if let project = alt?.project {
    let object = TapSourceJSON.jsonObject(project: project)
    check("re-export keeps news", object["news"] != nil)
    check("re-export keeps featuredApps", object["featuredApps"] != nil)
    let apps = object["apps"] as? [[String: Any]] ?? []
    check("re-export keeps appPermissions",
          apps.first?["appPermissions"] != nil)
    let versions = apps.first?["versions"] as? [[String: Any]] ?? []
    checkEqual("re-export versions latest+older", versions.count, 2)
    checkEqual("re-export versions[1] is the old one",
               versions.last?["version"] as? String, "1.0")
}

// MARK: - ESign array fixture

let esignJSON = """
[
  {"name": "ESign App", "bundleID": "com.example.esignapp",
   "version": "1.0", "downloadURL": "https://example.com/esign.ipa"}
]
"""
let esign = TapImport.parse(data: Data(esignJSON.utf8),
                            sourceURL: "https://example.com/esign.json")
check("esign array imports", esign != nil)
checkEqual("esign format name", esign?.formatName, "ESign (app list)")
checkEqual("esign app count", esign?.project.apps.count, 1)
check("esign note explains filled-in source fields",
      esign?.notes.contains { $0.contains("bare app list") } == true)

// MARK: - Rejections

check("garbage rejected",
      TapImport.parse(data: Data("not json".utf8),
                      sourceURL: "https://example.com/x.json") == nil)
check("JSON without apps rejected",
      TapImport.parse(data: Data("{\"hello\": 1}".utf8),
                      sourceURL: "https://example.com/x.json") == nil)
check("empty rejected",
      TapImport.parse(data: Data(), sourceURL: "https://example.com/x.json") == nil)

// Price with no route imports as paid-missing-route, not free.
let orphanPrice = """
{"name": "Orphan", "apps": [
  {"name": "Orphan App", "bundleID": "com.example.orphan",
   "version": "1.0", "downloadURL": "https://example.com/o.ipa",
   "price": 9.99}
]}
"""
let orphan = TapImport.parse(data: Data(orphanPrice.utf8),
                             sourceURL: "https://example.com/o.json")
checkEqual("orphan price imports as paid url kind",
           orphan?.project.apps.first?.paymentKind, .url)
checkEqual("orphan price kept", orphan?.project.apps.first?.price, 9.99)

print("TapImportHostTest: \(passed)/\(total) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
