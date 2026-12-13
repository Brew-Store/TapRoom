// TapValidationHostTest.swift
//
// Taproom v1.0.0 — validation rules. Foundation only.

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

func errors(_ project: TapProject) -> [TapIssue] {
    TapValidation.errors(in: TapValidation.validate(project: project))
}
func warnings(_ project: TapProject) -> [TapIssue] {
    TapValidation.validate(project: project).filter { $0.severity == .warning }
}
func hasError(_ project: TapProject, containing text: String) -> Bool {
    errors(project).contains { $0.message.contains(text) }
}
func hasWarning(_ project: TapProject, containing text: String) -> Bool {
    warnings(project).contains { $0.message.contains(text) }
}

func cleanApp(bundleID: String = "com.example.app", version: String = "1.0") -> TapApp {
    var app = TapApp()
    app.name = "App"
    app.bundleID = bundleID
    app.version = version
    app.versionDate = Date()
    app.appDescription = "Description."
    app.downloadURL = "https://example.com/app.ipa"
    app.iconURL = "https://example.com/icon.png"
    app.screenshots = ["https://example.com/shot.png"]
    app.sizeBytes = 1000
    app.minimumOSVersion = "17.0"
    return app
}

func cleanProject(apps: [TapApp]) -> TapProject {
    var project = TapProject()
    project.title = "Repo"
    project.identifier = "com.example.repo"
    project.iconURL = "https://example.com/repo.png"
    project.apps = apps
    return project
}

// A clean project has no errors and no warnings.
let clean = cleanProject(apps: [cleanApp()])
check("clean project: no errors", errors(clean).isEmpty)
check("clean project: no warnings", warnings(clean).isEmpty)

// Duplicate bundleID@version — the vanishing-rows bug — is an error.
let dup = cleanProject(apps: [cleanApp(), cleanApp()])
check("duplicate bundleID@version is an error",
      hasError(dup, containing: "same bundle ID and version"))
check("duplicate error names the identity",
      hasError(dup, containing: "com.example.app@1.0"))

// Same bundle ID, different versions: warning, not error.
let twoVersions = cleanProject(apps: [
    cleanApp(version: "1.0"), cleanApp(version: "2.0")])
check("same bundle, two versions: no duplicate error",
      !hasError(twoVersions, containing: "same bundle ID and version"))
check("same bundle, two versions: warning",
      hasWarning(twoVersions, containing: "appears at 2 versions"))

// Case-variant bundle IDs warn.
let caseVariant = cleanProject(apps: [
    cleanApp(bundleID: "com.example.App"), cleanApp(bundleID: "com.example.app")])
check("case-variant bundle IDs warn",
      hasWarning(caseVariant, containing: "differ only by capitalisation"))

// Missing essentials are errors.
var noName = cleanApp(); noName.name = ""
check("app without name errors",
      hasError(cleanProject(apps: [noName]), containing: "no name"))
var noBundle = cleanApp(); noBundle.bundleID = ""
check("app without bundle ID errors",
      hasError(cleanProject(apps: [noBundle]), containing: "No bundle ID"))
var noVersion = cleanApp(); noVersion.version = ""
check("app without version errors",
      hasError(cleanProject(apps: [noVersion]), containing: "No version"))
var noDownload = cleanApp(); noDownload.downloadURL = ""
check("app without download URL errors",
      hasError(cleanProject(apps: [noDownload]), containing: "Download URL is missing"))
var badDownload = cleanApp(); badDownload.downloadURL = "not a url"
check("invalid download URL errors",
      hasError(cleanProject(apps: [badDownload]), containing: "not a valid"))
var ftpDownload = cleanApp(); ftpDownload.downloadURL = "ftp://example.com/app.ipa"
check("ftp download URL errors",
      hasError(cleanProject(apps: [ftpDownload]), containing: "not a valid"))

// http download + non-ipa extension warn.
var httpApp = cleanApp(); httpApp.downloadURL = "http://example.com/app.ipa"
check("http download warns",
      hasWarning(cleanProject(apps: [httpApp]), containing: "not https"))
var pageApp = cleanApp(); pageApp.downloadURL = "https://example.com/download"
check("non-ipa download warns",
      hasWarning(cleanProject(apps: [pageApp]), containing: "does not end in .ipa"))
var tipaApp = cleanApp(); tipaApp.downloadURL = "https://example.com/app.tipa"
check(".tipa download does not warn about extension",
      !hasWarning(cleanProject(apps: [tipaApp]), containing: "does not end in"))

// Paid with no route.
var paidNoRoute = cleanApp()
paidNoRoute.paymentKind = .url
paidNoRoute.price = 2.99
check("paid without checkout URL errors",
      hasError(cleanProject(apps: [paidNoRoute]), containing: "no checkout URL"))

var priceButFree = cleanApp()
priceButFree.price = 2.99
check("price with Free route errors",
      hasError(cleanProject(apps: [priceButFree]),
               containing: "payment route is Free"))

var patreonNoURL = cleanApp()
patreonNoURL.paymentKind = .patreon
patreonNoURL.price = 3
check("patreon without URL errors",
      hasError(cleanProject(apps: [patreonNoURL]), containing: "no Patreon page URL"))

var patreonWrongHost = cleanApp()
patreonWrongHost.paymentKind = .patreon
patreonWrongHost.price = 3
patreonWrongHost.patreonURL = "https://example.com/creator"
check("patreon URL off patreon.com warns",
      hasWarning(cleanProject(apps: [patreonWrongHost]),
                 containing: "not on patreon.com"))

var unlockHTTP = cleanApp()
unlockHTTP.paymentKind = .url
unlockHTTP.price = 4.99
unlockHTTP.paymentURL = "https://example.com/checkout"
unlockHTTP.paymentVerificationURL = "http://example.com/verify"
check("unlock-code verification over http errors",
      hasError(cleanProject(apps: [unlockHTTP]), containing: "must be https"))

var unlockHTTPS = unlockHTTP
unlockHTTPS.paymentVerificationURL = "https://example.com/verify"
check("unlock-code verification over https is clean",
      errors(cleanProject(apps: [unlockHTTPS])).isEmpty)

// Paid without price warns (button just says Pay).
var paidNoPrice = cleanApp()
paidNoPrice.paymentKind = .inApp
paidNoPrice.paymentURL = "https://checkout.example.com/pay"
check("paid without price warns",
      hasWarning(cleanProject(apps: [paidNoPrice]),
                 containing: "button just says"))

// Source-level checks.
var noTitle = cleanProject(apps: [cleanApp()])
noTitle.title = ""
check("source without name errors",
      hasError(noTitle, containing: "source has no name"))
var noIdentifier = cleanProject(apps: [cleanApp()])
noIdentifier.identifier = ""
check("source without identifier errors",
      hasError(noIdentifier, containing: "no identifier"))
var oddIdentifier = cleanProject(apps: [cleanApp()])
oddIdentifier.identifier = "myrepo"
check("non-reverse-domain identifier warns",
      hasWarning(oddIdentifier, containing: "not reverse-domain"))
let empty = cleanProject(apps: [])
check("empty source warns", hasWarning(empty, containing: "no apps or tweaks"))
check("empty source is not an error", errors(empty).isEmpty)

// Local-only icon warns; hosted icon does not.
var localIcon = cleanApp()
localIcon.iconURL = ""
localIcon.iconFileName = "ABC.png"
check("local-only app icon warns",
      hasWarning(cleanProject(apps: [localIcon]), containing: "only on this phone"))
var noIcon = cleanApp()
noIcon.iconURL = ""
check("missing app icon warns",
      hasWarning(cleanProject(apps: [noIcon]), containing: "letter tile"))

// Invalid screenshot / website / icon URLs error.
var badShot = cleanApp()
badShot.screenshots = ["https://example.com/ok.png", "ht tp://bad"]
check("invalid screenshot URL errors",
      hasError(cleanProject(apps: [badShot]), containing: "Screenshot 2"))
var badSite = cleanProject(apps: [cleanApp()])
badSite.websiteURL = "example"
check("invalid website URL errors",
      hasError(badSite, containing: "Website"))

// Tweaks.
var tweak = TapTweak()
tweak.name = "T"
tweak.bundleID = "com.example.t"
tweak.version = "1.0"
tweak.downloadURL = "https://example.com/t.dylib"
tweak.tweakDescription = "Does things."
tweak.type = "dylib"
var withTweak = cleanProject(apps: [cleanApp()])
withTweak.tweaks = [tweak]
check("clean tweak: no errors", errors(withTweak).isEmpty)

var badTweak = tweak
badTweak.downloadURL = ""
var withBadTweak = cleanProject(apps: [cleanApp()])
withBadTweak.tweaks = [badTweak]
check("tweak without download URL errors",
      hasError(withBadTweak, containing: "Download URL is missing"))

var oddTypeTweak = tweak
oddTypeTweak.type = "banana"
var withOddTweak = cleanProject(apps: [cleanApp()])
withOddTweak.tweaks = [oddTypeTweak]
check("unknown tweak type warns",
      hasWarning(withOddTweak, containing: "not one BrewStore knows"))

// Errors sort before warnings.
var mixed = cleanApp()
mixed.name = ""
mixed.iconURL = ""
let mixedIssues = TapValidation.validate(project: cleanProject(apps: [mixed]))
check("errors come before warnings",
      mixedIssues.first?.severity == .error
          && mixedIssues.last?.severity == .warning)

// URL helpers.
check("isValidHTTPURL https", TapValidation.isValidHTTPURL("https://example.com/a.ipa"))
check("isValidHTTPURL rejects spaces", !TapValidation.isValidHTTPURL("https://exa mple.com"))
check("isValidHTTPURL rejects bare host", !TapValidation.isValidHTTPURL("example.com"))
check("isHTTPSURL", TapValidation.isHTTPSURL("https://example.com"))
check("isHTTPSURL rejects http", !TapValidation.isHTTPSURL("http://example.com"))

print("TapValidationHostTest: \(passed)/\(total) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
