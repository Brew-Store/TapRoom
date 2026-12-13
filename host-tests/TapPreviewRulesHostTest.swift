// TapPreviewRulesHostTest.swift
//
// TapRoom v1.0.5 — preview fidelity rules. The preview must
// decide exactly what BrewStore's parser + source viewer decide
// for the JSON TapRoom emits: name fallbacks, Get/price/Pay,
// description hoisting, tweak badges, URL validity, search,
// empty state. Foundation only.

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

// MARK: - Source header

var project = TapProject()
project.title = "My Repo"
check("source name: title", TapPreviewRules.sourceDisplayName(project) == "My Repo")

project.title = ""
project.publishedURL = "https://raw.githubusercontent.com/me/repo/main/source.json"
check("source name: published host fallback",
      TapPreviewRules.sourceDisplayName(project) == "raw.githubusercontent.com")
check("source URL: published wins",
      TapPreviewRules.sourceURLString(project) == project.publishedURL)

project.publishedURL = ""
project.gitHubOwner = "me"
project.gitHubRepo = "repo"
check("source URL: GitHub raw form",
      TapPreviewRules.sourceURLString(project)
        == "https://raw.githubusercontent.com/me/repo/main/source.json")
check("source name: untitled when nothing known",
      TapPreviewRules.sourceDisplayName(project) == "Untitled source")

project.gitHubOwner = ""
check("source URL: nil when unknown",
      TapPreviewRules.sourceURLString(project) == nil)
check("format badge", TapPreviewRules.formatBadge == "BrewStore")
check("isHTTP http", TapPreviewRules.isHTTP("http://example.com/s.json"))
check("isHTTP https", !TapPreviewRules.isHTTP("https://example.com/s.json"))
check("isHTTP nil", !TapPreviewRules.isHTTP(nil))

// MARK: - App name fallback (parser: name → bundleID → Unknown App)

var app = TapApp()
app.name = "Cool App"
app.bundleID = "com.example.cool"
check("app name: authored", TapPreviewRules.appDisplayName(app) == "Cool App")
app.name = ""
check("app name: bundle ID fallback",
      TapPreviewRules.appDisplayName(app) == "com.example.cool")
app.bundleID = ""
check("app name: Unknown App", TapPreviewRules.appDisplayName(app) == "Unknown App")
app.name = " "
check("app name: whitespace counts as present (stringField)",
      TapPreviewRules.appDisplayName(app) == " ")

// MARK: - Button label (payButtonLabel over emitted fields)

var free = TapApp()
free.paymentKind = .free
check("button: free is Get", TapPreviewRules.buttonLabel(free) == "Get")
free.price = 2.99
check("button: free kind with stray price still Get (nothing emitted)",
      TapPreviewRules.buttonLabel(free) == "Get")
check("paid: free kind with stray price is not paid in BrewStore",
      !TapPreviewRules.isPaid(free))

var paid = TapApp()
paid.paymentKind = .url
check("button: paid no price is Pay", TapPreviewRules.buttonLabel(paid) == "Pay")
paid.price = 2.99
paid.currency = "USD"
check("button: priced shows amount", TapPreviewRules.buttonLabel(paid) == "$2.99")
paid.paymentKind = .inApp
check("button: in-app priced shows amount",
      TapPreviewRules.buttonLabel(paid) == "$2.99")
paid.paymentKind = .patreon
paid.price = 3
check("button: Patreon shows /mo", TapPreviewRules.buttonLabel(paid) == "$3.00/mo")
paid.price = nil
check("button: Patreon no price is Pay", TapPreviewRules.buttonLabel(paid) == "Pay")
paid.price = 0
check("button: zero price is Pay", TapPreviewRules.buttonLabel(paid) == "Pay")

// MARK: - Description / About (parser hoisting)

var described = TapApp()
described.appDescription = "Long description."
described.versionDescription = "What's new."
check("description: long description wins",
      TapPreviewRules.descriptionText(described) == "Long description.")
check("about: version notes", TapPreviewRules.aboutText(described) == "What's new.")

described.appDescription = ""
check("description: version notes hoisted when no long description",
      TapPreviewRules.descriptionText(described) == "What's new.")
check("about: still version notes (BrewStore shows both)",
      TapPreviewRules.aboutText(described) == "What's new.")

described.versionDescription = ""
check("description: empty when neither authored",
      TapPreviewRules.descriptionText(described).isEmpty)
check("about: empty when no version notes",
      TapPreviewRules.aboutText(described).isEmpty)

// MARK: - Screenshots

var shots = TapApp()
shots.screenshots = [" https://example.com/a.png ", "", "  ",
                     "https://example.com/b c.png", "ht tp://bad/x.png"]
let shotURLs = TapPreviewRules.screenshotURLs(shots, base: nil)
check("screenshots: trimmed, blanks dropped, spaces encoded, bad scheme dropped",
      shotURLs.map(\.absoluteString) == ["https://example.com/a.png",
                                         "https://example.com/b%20c.png"])

// MARK: - Info rows

var info = TapApp()
info.category = "Games"
info.sizeBytes = 1_500_000
info.minimumOSVersion = "17.0"
info.bundleID = "com.example.info"
let rows = TapPreviewRules.infoRows(info, sourceName: "My Repo")
check("info rows: BrewStore labels in order",
      rows.map(\.label) == ["Category", "Source", "Size", "Minimum iOS", "Bundle ID"])
check("info rows: values",
      rows[0].value == "Games" && rows[1].value == "My Repo"
        && rows[3].value == "17.0" && rows[4].value == "com.example.info")
check("info rows: size formatted", rows[2].value != "—" && !rows[2].value.isEmpty)

let bareRows = TapPreviewRules.infoRows(TapApp(), sourceName: "")
check("info rows: all em-dash when empty",
      bareRows.allSatisfy { $0.value == "—" })
var zeroSize = TapApp()
zeroSize.sizeBytes = 0
check("info rows: zero size is em-dash (not emitted)",
      TapPreviewRules.infoRows(zeroSize, sourceName: "S")[2].value == "—")

// MARK: - Tweak name + badge (buildTweak)

var tweak = TapTweak()
tweak.name = "Cool Tweak"
tweak.bundleID = "com.example.tweak"
check("tweak name: authored", TapPreviewRules.tweakDisplayName(tweak) == "Cool Tweak")
tweak.name = ""
check("tweak name: bundle ID fallback",
      TapPreviewRules.tweakDisplayName(tweak) == "com.example.tweak")
tweak.bundleID = ""
check("tweak name: Unknown Tweak",
      TapPreviewRules.tweakDisplayName(tweak) == "Unknown Tweak")

tweak.type = "dylib"
check("badge: authored dylib", TapPreviewRules.tweakBadge(tweak, base: nil) == "DYLIB")
tweak.type = "Framework"
check("badge: authored type case-insensitive",
      TapPreviewRules.tweakBadge(tweak, base: nil) == "FRAMEWORK")
tweak.type = "banana"
tweak.downloadURL = "https://example.com/x.dylib"
check("badge: unknown authored type is TWEAK, filename not consulted",
      TapPreviewRules.tweakBadge(tweak, base: nil) == "TWEAK")

tweak.type = ""
check("badge: inferred from download filename",
      TapPreviewRules.tweakBadge(tweak, base: nil) == "DYLIB")
tweak.downloadURL = "https://example.com/package.deb"
check("badge: inferred deb", TapPreviewRules.tweakBadge(tweak, base: nil) == "DEB")
tweak.downloadURL = "https://example.com/download?id=3"
check("badge: download URL, unknown extension is DEB",
      TapPreviewRules.tweakBadge(tweak, base: nil) == "DEB")
tweak.downloadURL = ""
check("badge: no type, no download is TWEAK",
      TapPreviewRules.tweakBadge(tweak, base: nil) == "TWEAK")

// MARK: - URL validity (resolveURL mirror — button disabled state)

let base = URL(string: "https://example.com/repo/source.json")
check("url: absolute https",
      TapPreviewRules.downloadURL("https://example.com/a.ipa", base: base) != nil)
check("url: empty is nil", TapPreviewRules.downloadURL("", base: base) == nil)
check("url: whitespace is nil",
      TapPreviewRules.downloadURL("   ", base: base) == nil)
check("url: relative resolves against source",
      TapPreviewRules.downloadURL("apps/a.ipa", base: base)?.absoluteString
        == "https://example.com/repo/apps/a.ipa")
check("url: spaces percent-encoded, still valid",
      TapPreviewRules.downloadURL("https://example.com/My App.ipa", base: base) != nil)
check("url: malformed scheme rejected",
      TapPreviewRules.downloadURL("ht tp://example.com/a.ipa", base: base) == nil)

// MARK: - Search + empty state

var a1 = TapApp(); a1.name = "Alpha"; a1.developerName = "Dev One"; a1.category = "Games"
var a2 = TapApp(); a2.name = "Beta"; a2.developerName = "Dev Two"; a2.category = "Tools"
var a3 = TapApp(); a3.bundleID = "com.example.gamma"
let apps = [a1, a2, a3]
check("search: empty query keeps all",
      TapPreviewRules.filteredApps(apps, search: "").count == 3)
check("search: name match",
      TapPreviewRules.filteredApps(apps, search: "alp").map(\.name) == ["Alpha"])
check("search: developer match",
      TapPreviewRules.filteredApps(apps, search: "dev two").map(\.name) == ["Beta"])
check("search: category match",
      TapPreviewRules.filteredApps(apps, search: "games").map(\.name) == ["Alpha"])
check("search: fallback name match",
      TapPreviewRules.filteredApps(apps, search: "gamma").count == 1)
check("search: no match",
      TapPreviewRules.filteredApps(apps, search: "zzz").isEmpty)

var t1 = TapTweak(); t1.name = "Tweaky"; t1.tweakDescription = "Does things"; t1.category = "UI"
var t2 = TapTweak(); t2.name = "Other"; t2.tweakDescription = "Stuff"; t2.category = "System"
check("search tweaks: description match",
      TapPreviewRules.filteredTweaks([t1, t2], search: "things").map(\.name) == ["Tweaky"])
check("search tweaks: category match",
      TapPreviewRules.filteredTweaks([t1, t2], search: "system").map(\.name) == ["Other"])

check("empty state: not searching",
      TapPreviewRules.emptyStateText(searching: false)
        == "No apps or tweaks in this source yet. Tap Refresh to fetch it again.")
check("empty state: searching",
      TapPreviewRules.emptyStateText(searching: true)
        == "No apps or tweaks match that search.")

print("TapPreviewRulesHostTest: \(passed)/\(total) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
