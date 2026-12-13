# TapRoom — Build Notes

TapRoom is the creator side of BrewStore: BrewStore consumes
sources, TapRoom builds / previews / validates / publishes them
from the phone. Approved by Devon 2026-12-12 ("sure, build
taproom"). IPA goes to Devon first; nothing is published (no
GitHub repo/release/site for TapRoom itself) until he says so.

Identity: TapRoom (capital R since v1.0.2; bundle ID unchanged),
`com.speakthepeak.taproom`, min iOS 17.0,
amber #FF9500 → deep copper #B05410 (distinct from BrewStore's
orange-red #FF3B30→#FF6A00, same family), GPL-3.0, no telemetry,
no signing, no certificate handling, no binary hosting.

## v1.0.6 build 7 — 2026-12-12

Delivered: `~/workspace/your_files/TapRoom-v1.0.6.ipa`
(719,317 bytes, MD5 `7a619cee5d44ee9ed0042f0df1ddfc09`,
unsigned, Info.plist readback 1.0.6/7, display name TapRoom,
min iOS 17.0, `ipedle inspect` OK, zip/testzip clean, AppIcon
PNGs byte-identical to `Icon.png`) + source zip.
Host-verified only — NOT verified on a real iPhone; real
scroll/edit smoothness with Devon's 200+ app source is his
on-device test. Nothing published; Devon decides.

Performance pass. Devon: with a huge source (200+ apps)
TapRoom lags like BrewStore. Same look, same features —
preview still matches BrewStore's source viewer exactly.

Causes found in TapRoom's code (synthetic 300-app/50-tweak
host benchmark, before → after; host numbers are noisy under
parallel builds and Linux Foundation is slower than iOS, so
treat them as relative):
- Save ~2,019 ms → ~44 ms: every save encoded each project,
  parsed it back to objects, then pretty-printed the whole
  file — synchronously on the main thread. Now single-pass
  fragment join, debounced + coalesced off-main, generation-
  guarded so a stale background save can never overwrite a
  flush. projects.json is compact JSON now (same document,
  load unchanged; damaged records still verbatim/visible,
  whole-file still blocks save).
- Publish screen: validation (~126 ms host) ran several
  times per render and source.json generation (~1,293 ms
  host) + file write ran on EVERY render via a computed
  property; QR regenerated per render. Now one
  TapPublishSnapshot (issues/errors/local-icons/export data)
  per project fingerprint, computed off-main, debounced
  350 ms after edits, previous snapshot stays on screen;
  exact revalidation at publish tap; QR cached; diff
  parse+compare off-main; icon-file reads off-main.
- Icons: every row render re-read its icon file from disk
  and decoded full-size; remote icons were AsyncImage
  full-size decodes per appearance. Now downsampled
  thumbnails (ImageIO, 3x capped 216px) in NSCache for both
  local and remote, letter tile while loading/on failure
  exactly as before.
- Row re-renders: every editor keystroke republished the
  whole project list. Editor/preview/project-list rows are
  now Equatable on rendered fields; preview rows are
  precomputed models (name/button/download-disabled/search
  fields) built once per project fingerprint and cached —
  search matches host-tested identical to the old filter.
  Editor buttonText across 300 rows ~31 ms → ~4 ms
  (NumberFormatter cached per currency; ISO8601/Date
  formatters cached too).
- Load: whole file parsed, each record re-serialised, then
  decoded; tolerant field decode tried up to 4 throwing
  decodes per field. Now one decode pass with per-record
  damaged isolation, one TapJSONValue decode per field,
  semantics host-tested against the old rules. Import parse
  also moved off-main.

Trade-offs, plainly: Publish checks/export can lag an edit
by the 350 ms debounce (previous results stay visible;
publish tap revalidates exactly, so nothing unsafe slips
through). Search is not debounced — precomputed fields made
it cheap enough to stay immediate. Export/publish JSON
generation is still the same pretty-printed sorted-keys
output; it just runs once per change off-main instead of
per render on-main.

Verification: host suite 477/477, 0 failures — previous 415
(incl. 113/113 BrewStore-parser round-trip, 61/61 preview
rules) + new TapPerfHostTest 62/62 (row-model/search/snapshot
equivalence, tolerant-decode semantics, single-pass save
format + damaged preservation + generation guard, formatter
caches, 300-app timing smoke).

## v1.0.5 build 6 — 2026-12-12

Delivered: `~/workspace/your_files/TapRoom-v1.0.5.ipa`
(685,413 bytes, MD5 `42413eb18b7c1f2e7430062cb68de788`,
unsigned, Info.plist readback 1.0.5/6, display name TapRoom,
min iOS 17.0, `ipedle inspect` OK, zip/testzip clean, AppIcon
PNGs byte-identical to `Icon.png`) + source zip.
Host-verified only — NOT verified on a real iPhone; the exact
visual match needs Devon's side-by-side (TapRoom preview vs
the same source in BrewStore). Nothing published; Devon
decides.

Preview fidelity. Devon: TapRoom is "GREAT so far"; one
adjustment — "the source preview menu looks decent, i just
want it to look EXACTLY like brewstores source viewer, not
the ENTIRE APP, just the part of the menu for previewing
sources". Only the preview changed; TapRoom's own chrome
(navigation, editor screens) is untouched.

The preview now replicates BrewStore's source viewer from
its own view code (read-only reference in
`~/workspace/brustore-131`):

- `BrewSourceDetailView.swift` — insetGrouped list; header
  row (56 icon, headline name + "BrewStore" format badge,
  caption URL line), HTTP warning row, Enabled toggle;
  "Apps (N)" / "Tweaks (N)" sections; app rows (60 icon,
  headline name, subheadline developer, caption "Version X",
  gradient Get/price/Pay pill: subheadline bold, h-pad 18,
  v-pad 6, corner radius 16); tweak rows with **no icon**
  (type badge, caption version, caption description 2 lines,
  Download pill h-pad 12 / v-pad 5 / radius 14, or "No
  download"); searchable with BrewStore's exact filter fields
  and prompt; exact empty-state wording; nav title = source
  name, inline; orange tint over the preview subtree
  (BrewStore tints its whole app orange).
- `BruAppDetailView` (TodayView.swift) — app detail is now a
  **sheet** like BrewStore's, not a push: ScrollView, spacing
  20; header (72 icon, title3 bold name 2 lines, subheadline
  developer, caption version); Description → Screenshots →
  About; info card (Category / Source / Size / Minimum iOS /
  Bundle ID, secondary 0.08, radius 12, "—" fallbacks);
  prominent Get/Pay button (borderedProminent, orange tint,
  arrow.down.circle.fill / creditcard.fill); Close button.
  Subtitle and release date no longer show — BrewStore's
  detail page does not show them.
- `BruTweakDetailView` (TweaksView.swift) — tweak sheet:
  title3 bold name + badge, Version / From / size lines,
  About, prominent Download button, nav title "Tweak".
- `BruScreenshotView` — 320-height cells, width from aspect,
  180 × 320 loading/failure tiles, secondary 0.08, radius 12,
  spacing 10.
- `BruAppIconView` — corner radius size × 0.22, letter tile
  on the red #FF3B30 → orange #FF6A00 gradient with bold
  0.42-size letter, no stroke (the preview no longer uses
  TapRoom's amber icon view). A locally picked icon stands
  in for the hosted copy publishing creates.

Decisions behind the pixels live in new Foundation-only
`TapPreviewRules.swift`, mirroring BrewStore's parser
(`BrewSourceParser.buildApp` / `buildTweak`) and
`payButtonLabel` over the JSON TapRoom emits: empty app name
shows bundle ID then "Unknown App" (tweaks likewise); the
button follows the emitted payment fields (Free kind shows
Get even with a stray price typed, since nothing is emitted;
paid kinds show price or "Pay", Patreon "/mo"); description
hoisting is reproduced faithfully (version-notes-only apps
show the notes in both Description and About, as BrewStore
does); tweak badge from authored type, else download file
name, else DEB/TWEAK; URL validity mirrors
`BruSourceParser.resolveURL`, so a button BrewStore would
disable is disabled in preview. Data is the project being
edited, unsaved edits included.

Two faithful-rendering findings: BrewStore's source page
never shows the source subtitle or description (its parser
does not read them into `BruSource`; subtitle is always ""),
so the preview no longer shows them either — the preview now
tells that truth instead of flattering the author. And the
header URL line shows the published URL, or the GitHub raw
URL a publish will create; a project with neither omits the
line rather than inventing a URL.

Preview stays non-functional: Get/Pay/Download render as
BrewStore's and tapping one shows a plain "Preview" note;
Enabled toggle and search are view-local. BrewStore's
Refresh/Delete toolbar buttons and Last updated / error /
refreshing rows are actions and transient fetch state, not
source content, so they are not faked.

### Verification (host-side)

`host-tests/run-host-tests.sh` — **415/415 checks, 0
failures** (incl. the 113/113 BrewStore-parser round-trip).
New `TapPreviewRulesHostTest` 61/61: source name/URL
fallbacks, HTTP warning condition, app/tweak name fallbacks,
Get/price/Pay incl. the stray-price and Patreon cases,
description hoisting, screenshot filtering/encoding, info
rows and "—" fallbacks, tweak badge derivation, URL validity
(relative resolution, space encoding, malformed scheme),
search filtering, empty-state wording. Visual fidelity
itself is source proof against BrewStore's view code — the
values above are copied from it, not approximated.

### Honest gaps

- **Not verified on a real iPhone.** Exact visual match
  needs Devon's side-by-side: TapRoom preview vs the same
  source opened in BrewStore (header, rows, app sheet, tweak
  sheet, light and dark).
- Standing gaps unchanged (picker fix on device, GitHub
  publish live round-trip, Assets.car-only icons, no binary
  hosting, Scarlet/APT import unsupported).

## v1.0.4 build 5 — 2026-12-12

Delivered: `~/workspace/your_files/TapRoom-v1.0.4.ipa`
(626,559 bytes, MD5 `5d9db163a86cffb312ed8aaef951367d`, unsigned, Info.plist readback 1.0.4/5, display
name TapRoom, min iOS 17.0, `ipedle inspect` OK, zip/testzip
clean, AppIcon PNGs byte-identical to `Icon.png`) + source
zip. Host-verified only — NOT verified against live GitHub
from here; Devon's on-device publish is the real test.
Nothing published; Devon decides.

Bug fix. Devon, on device: GitHub publish "doesn't publish
the source.json to github, it only creates the repo" — the
fixture-tested path meeting live GitHub.

Root cause (in code): the publish flow created the repo, then
uploaded icons first, then source.json, with **no retry
anywhere and no verification**. GitHub can answer contents
calls with 404/409 for a short while after a repo is created
(the repo and its auto-init commit are still settling), so
the first contents call after creation — an icon upload, or
source.json itself — could fail and abort the whole publish
with the repo created and nothing in it. Errors also didn't
name which step failed, and success was claimed on the PUT
response alone without checking the file landed.

Fix (`TapGitHub.swift`, `PublishView.swift`):

- Contents writes retry transient answers — 404/409 (fresh
  repo settling / still empty) and 422 (SHA went stale) —
  up to 5 attempts with bounded backoff (0.5/1/2/4 s),
  re-checking the current SHA each attempt. Auth/permission
  failures are not retried.
- An icon upload failure no longer blocks source.json: it is
  collected as a plainly-worded warning shown in the publish
  section, and publishing continues.
- Publish verifies before claiming success: after committing
  source.json it reads the file back from GitHub and requires
  the exact bytes (or the blob SHA from the write response)
  to match, retrying briefly for propagation. A mismatch is
  an error that says so — never a false success, and the
  source URL is only shown/saved after verification.
- Every error names its step ("Publishing source.json
  failed: …", "Creating owner/repo failed: …"). The 403
  message now names the permission: classic token needs
  `repo` scope; fine-grained needs Contents: Read and write
  (plus Administration: Read and write to create the repo) —
  so a token that can create a repo but not write contents
  says so plainly instead of leaving an empty repo.
- Contents paths are escaped per component. Token handling
  unchanged: Keychain only, never logged.

### Verification (host-side)

`host-tests/run-host-tests.sh` — **354/354 checks, 0
failures** (incl. the 113/113 BrewStore-parser round-trip).
`TapGitHubHostTest` grew 41 → 62: fresh repo create →
contents PUT 404 → retry → verified success (the Devon
case), existing repo with source.json (SHA update) and
without (create), empty-repo 409 on the SHA check, contents
PUT 403 → step + permission error with no retry and no
success claim, verification read-back mismatch → error, icon
upload failure → source.json still lands with a plain
warning. Fake transport with queued responses; no real
GitHub calls.

### Honest gaps

- **Not verified against live GitHub from here.** The fix is
  proven against fixtures modelling GitHub's documented
  answers; Devon's on-device publish (fresh repo, then
  republish) is the real test. If his token lacks Contents
  write permission, the app now says exactly that instead of
  silently creating an empty repo.
- Standing gaps unchanged (picker fix on device,
  Assets.car-only icons, no binary hosting, Scarlet/APT
  import unsupported).

## v1.0.3 build 4 — 2026-12-12

Delivered: `~/workspace/your_files/TapRoom-v1.0.3.ipa`
(619,089 bytes, MD5 `e34f2ddd4b21982651eaac4cc3483413`, unsigned,
Info.plist readback 1.0.3/4, display name TapRoom, min iOS 17.0,
`ipedle inspect` OK, zip/testzip clean) + source zip.
Host-verified only — NOT verified on a real iPhone. Nothing
published; Devon decides.

One wording change Devon asked for, no other code changes:
removed the "no telemetry" claim from the About section in
Settings. Before: "No telemetry. Free software under the GNU
General Public License v3.0." After: "Free software under the
GNU General Public License v3.0." Wording only — no telemetry
or analytics added; the app still has none. Version bumped
1.0.2/3 → 1.0.3/4 in `ipeddle.toml`, `Info.plist`, and the
`Taproom` constants in `TapModels.swift`; no host tests pin
the version.

### Verification (host-side)

`host-tests/run-host-tests.sh` — **333/333 checks, 0 failures**
(incl. the 113/113 BrewStore-parser round-trip, native +
AltStore-family). Removed text confirmed gone from
`SettingsView.swift` and absent from the delivered binary;
App Store-style icon PNGs in the IPA byte-identical to
`Icon.png`.

### Honest gaps

- **Not verified on a real iPhone** — same standing gaps as
  v1.0.2 (icon look, picker fix on device, GitHub publish
  fixture-tested only, Assets.car-only icons, no binary
  hosting, Scarlet/APT import unsupported).

## v1.0.2 build 3 — 2026-12-12

Delivered: `~/workspace/your_files/TapRoom-v1.0.2.ipa`
(619,069 bytes, MD5 `c9746d601af4a868a4d2771274a31715`, unsigned,
Info.plist readback 1.0.2/3, min iOS 17.0, `ipedle inspect` OK,
zip/testzip clean) + source zip. Host-verified only — NOT
verified on a real iPhone. Nothing published; Devon decides.

Two changes Devon asked for, no other code changes:

1. **Icon restyled to the shared App Store-based spec** (same
   spec BrewStore's icon was restyled to in parallel): based on
   the iOS 17 App Store icon — full-bleed diagonal gradient,
   lighter top-left → deeper bottom-right, one flat pure-white
   symbol centered, no inset outline ring, no drop shadow, no
   extra decoration. TapRoom's version: amber #FF9500 top-left
   → deep copper #B05410 bottom-right, white tap/faucet +
   droplet. This replaces v1.0.1's vertical gradient + white
   inset outline + black corners (artwork is now a full-bleed
   square; iOS applies the squircle mask). The negative-space
   "T" cut into the riser is **kept**: rendered and viewed at
   420/180/120/60 px squircle-masked, it stays crisp and
   legible at 180 px (60 pt @3x home-screen size) and 120 px,
   and at 60 px it reads as a clean notch without muddying the
   tap silhouette. Only the style/gradient treatment follows
   the App Store icon — no Apple glyph/artwork copied.
   `make_icon.py` regenerates `Icon.png` (1024×1024,
   supersampled); all four AppIcon PNGs in the IPA verified
   byte-identical to it.
2. **Renamed Taproom → TapRoom** (capital R) everywhere
   user-visible: CFBundleDisplayName, CFBundleName, .app bundle
   and executable name (TapRoom.app), in-app strings/titles,
   README/BUILD-NOTES headings, deliverable filenames, GitHub
   commit messages / repo description / User-Agent. Bundle ID
   stays `com.speakthepeak.taproom`; internal identifiers
   (Tap* types, module/target name, `taproom://` scheme) are
   unchanged. The on-disk store folder follows the rename
   (Documents/TapRoom/): `TapStore.migratedBaseURL` renames a
   pre-rename Documents/Taproom/ folder in place (via a temp
   name, since iOS volumes are usually case-insensitive) so
   existing projects carry over; on any failure the old folder
   stays in use rather than starting empty. Host-tested
   (+5 checks).

The v1.0.1 compiled-in file-picker fix is unchanged.

### Verification (host-side)

`host-tests/run-host-tests.sh` — **333/333 checks, 0 failures**
(the v1.0.1 328 incl. the 113/113 BrewStore-parser round-trip,
plus 5 rename-migration checks in TapStoreHostTest, now 36/36).

### Honest gaps

- **Not verified on a real iPhone** — icon look on the home
  screen next to BrewStore's, the TapRoom name everywhere, and
  the store-folder rename on a case-insensitive volume all need
  Devon's on-device check.
- The v1.0.1 picker fix still needs Devon's on-device
  confirmation (pickers open/return files certificate-signed,
  no tweak injected).
- GitHub publish still fixture-tested only; v1.0.0 gaps stand
  (Assets.car-only icons, no binary hosting, Scarlet/APT
  import unsupported).

## v1.0.1 build 2 — 2026-12-12

Delivered: `~/workspace/your_files/Taproom-v1.0.1.ipa`
(706,004 bytes, MD5 `bb2f533bd133db8bb2703b283bf4a356`, unsigned,
Info.plist readback 1.0.1/2, min iOS 17.0, `ipedle inspect` OK,
zip clean) + source zip. Host-verified only — NOT verified on a
real iPhone. Nothing published; Devon decides if it's ready.

Two changes Devon asked for:

1. **Icon more like BrewStore's.** Redrawn in BrewStore's visual
   family: full-bleed squircle with the thin white inset outline,
   vertical gradient (amber #FF9500 → copper #B05410, replacing
   v1.0.0's diagonal amber→dark-copper), flat pure-white bold
   glyph with no shadow, and a negative-space initial letter in
   the background gradient. Taproom keeps its own motif — the
   tap/faucet + droplet with a "T" cut into the riser (BrewStore
   is the mug + steam with a "B") — siblings, not twins; the
   amber/copper identity stays distinct from BrewStore's
   red-orange. `make_icon.py` regenerates `Icon.png` (1024×1024,
   supersampled); verified embedded in the IPA (all four
   AppIcon PNGs byte-identical to the new `Icon.png`).
2. **File pickers work with no Fix File Picker tweak.** The same
   compiled-in fix BrewStore (v1.0.7+) and ESign Clean ship,
   ported into `Sources/Taproom/FilePickerFix/` (see its
   VENDORED-FROM.txt): Feather/RyukSign's FilePickerFix.m
   (GPL-3.0, copy-mode forcing + relocate picked files into tmp)
   + BrewStore's HostIdentityFix.m (rewrites the document
   picker's host identifier to the signed app ID when a re-sign
   made them disagree; self-gating). Entry point renamed
   `TapFilePickerFixInstall()`, called from `TaproomApp.init`
   before any picker can appear; ARC forced on in Package.swift
   like BrewStore. No bundled .dylib — Taproom doesn't sign
   other apps, only its own pickers need to work. Picker audit:
   the IPA `fileImporter` (ProjectView) is the document picker
   the fix covers, and its handler already reads via
   security-scoped access; the icon PhotosPicker
   (Components.swift, `loadTransferable`) and the opened-.json
   path (TaproomApp `onOpenURL`, security-scoped) don't go
   through the document picker and need nothing. The identity
   decision rule is specified in `TapPickerIdentity.swift`
   (ported from BrewStore's BrewPickerIdentity) and host-tested
   (`TapPickerIdentityHostTest`, 8/8).

### Verification (host-side)

`host-tests/run-host-tests.sh` — **328/328 checks, 0 failures**
(the v1.0.0 320 incl. the 113/113 BrewStore-parser round-trip,
plus the new 8/8 picker-identity test). Binary spot-check:
`TapFilePickerFix` / `[FilePickerFix]` / `DOCConfiguration`
strings present in the delivered executable; deprecated-API
warnings only from the vendored file (same as BrewStore).

### Honest gaps

- **Not verified on a real iPhone.** The picker fix is the same
  code path BrewStore/ESign Clean ship, but Devon must confirm
  the IPA and icon pickers open and return files on device when
  Taproom is certificate-signed with no tweak injected.
- GitHub publish still fixture-tested only (needs Devon's token,
  repo scope; untested against live GitHub).
- Everything else from v1.0.0's gaps stands (Assets.car-only
  icons, no binary hosting, Scarlet/APT import unsupported).

## v1.0.0 build 1 — 2026-12-12

Delivered: `~/workspace/your_files/Taproom-v1.0.0.ipa`
(532,580 bytes, MD5 `cb45aab9a30ed70c74bbd0f1471a1b15`, unsigned,
Info.plist readback 1.0.0/1, min iOS 17.0, `ipedle inspect` OK,
zip clean) + source zip. Host-verified only — NOT verified on a
real iPhone.

### What shipped

1. **Source projects** — list/create/edit/delete; title, subtitle,
   description, icon (picked image and/or URL), identifier
   (auto-suggested, editable), website, tint colour. Persisted
   under `Documents/Taproom/` (`projects.json` + `Icons/`),
   visible in Files. Tolerant per-record decoding: a damaged
   record is shown as damaged, preserved verbatim across saves,
   never silently dropped (the BrewStore v1.0.11 lesson); a
   whole-file-unreadable `projects.json` blocks saving rather
   than being overwritten with `[]`.
2. **Apps authoring** — add/edit/delete/reorder.
   - From a picked `.ipa`/`.tipa`: bundle ID, version, name,
     minimum iOS, size, and icon read out of the file (BrewStore's
     fast random-access reader, adapted; Assets.car-only icons
     fall back with a plain note). The author supplies the
     download URL — UI says plainly Taproom does not host binaries.
   - Manually: every field editable (name, bundleID, developer,
     subtitle, version, versionDate, size, downloadURL, iconURL,
     description, screenshots, category, minimumOSVersion).
   - Paid apps: price/currency, payment type (external URL /
     in-app / Patreon), paymentURL, paymentVerificationURL
     (unlock codes), patreonURL + tiers — exactly the fields
     BrewStore's parser reads, with the honesty notes (Pay gate
     is voluntary, not DRM) in the editor.
3. **Tweaks authoring** — name, bundleID, version, downloadURL,
   description, type, category, size, icon.
4. **Live preview** — BrewStore-style source header, app rows
   (icon/name/subtitle/Get-price-Pay pill), app detail (header,
   description, screenshots strip, version notes). Preview only.
5. **Validation** — errors vs warnings, plain messages. Errors
   block GitHub publish; export stays allowed with problems
   shown. Catches duplicate `bundleID@version` (the exact bug
   that made rows vanish in BrewStore), missing/invalid download
   URLs, paid app with no payment route, price-with-Free-route,
   Patreon app with no Patreon URL, unlock-code verification URL
   not https, invalid URLs anywhere. Warnings: no icon/screenshots/
   description/size/min-OS/date, http download, non-.ipa URL,
   same bundle at multiple versions, case-variant bundle IDs,
   local-only icons, odd identifier/tint/currency.
6. **Export** — dual-format `source.json` exactly like
   BrewStore-Source: `bruStoreVersion: 1` + AltStore-family
   `apps` with both `bundleID`/`bundleIdentifier`, `versions`
   array, `minOSVersion`, `localizedDescription`, per-app
   `patreon` object. Share sheet, copy JSON.
7. **Publish to GitHub** — token in Settings, Keychain only,
   never logged. Create-or-update the named repo (public,
   auto-init), upload picked icons to `icons/<file>.png` first
   (rewriting iconURLs to the raw URLs), then commit
   `source.json` (update with current SHA when it exists).
   Result is the raw.githubusercontent source URL. Plain errors
   for auth failure (401 → scope advice), rate limit, missing
   repo under another owner, name taken (422), network failure.
8. **Import existing source** — paste a URL (or open a `.json`
   file, or `taproom://import?url=`): BrewStore native,
   AltStore-family, and ESign app-list forms parse into an
   editable project. Unknown root/app/tweak fields and older
   `versions` entries are preserved and re-emitted; screenshot
   dimensions/grouping flattening is noted plainly. A
   raw.githubusercontent URL also fills in owner/repo for
   republishing.
9. **Diff before republish** — with a published URL, publishing
   first fetches the live JSON and shows added/removed/changed
   apps, tweaks, and source fields in a confirmation; a manual
   "Check what's changed" does the same on demand.
10. **Add-to-BrewStore** — `brewstore://source?url=<encoded>`
    link (form verified against BrewStore's real `BruURLCode`
    parser in the round-trip test), copy buttons, QR code
    (CoreImage), and Open in BrewStore when installed.

### Architecture

Logic is Foundation-only and host-tested on Linux; SwiftUI views
sit on top (views do not compile on the host — same constraint
as BrewStore).

- `TapModels.swift` — authoring models, tolerant decoding,
  `TapJSONValue` for preserved unknown fields.
- `TapSourceJSON.swift` — dual-format generator + brewstore link.
- `TapValidation.swift`, `TapImport.swift`, `TapDiff.swift`,
  `TapStore.swift`, `TapGitHub.swift` (pure request builders /
  response parsers; client transport injectable for tests),
  `TapIPA.swift` (adapted from BrewStore's `BruIpaInfo`).
- `ZipArchive.swift` / `ZipInflate.swift` / `CZlib/` — copied
  from BrewStore (same owner, GPL-3.0, headers preserved).
- `TapAppState.swift` + `Views/` — SwiftUI app.
- `make_icon.py` — faucet icon on amber→copper gradient, drawn
  programmatically (no copyrighted artwork).

Build: `export PATH="$HOME/.local/bin:$PATH" && ipeddle build`
in `~/workspace/taproom/`. Version/build live in three places:
`ipedle.toml`, `Info.plist`, `Taproom` constants in
`TapModels.swift`.

### Verification (host-side)

`host-tests/run-host-tests.sh` — **320/320 checks, 0 failures**:

- `TapRoundTripHostTest` 113/113 — fixture project (free app
  with screenshots + description, priced paid app, Patreon app
  with tiers, unlock-code app, in-app paid app, tweak) generated
  by Taproom and parsed by BrewStore's **real** parser
  (`BrewSourceParser.swift` + `BrewPayment.swift` +
  `BrewURLCodes.swift` from `~/workspace/brustore-131`, models
  stub — the BrewStore-Source verification compile). Both paths:
  native (all fields incl. tiers, verification URL, tweak) and
  AltStore-family with `bruStoreVersion` stripped (apps/payment/
  tiers survive; tweaks dropped by design). Plus dual-format key
  shape, icon rewrites, preserved-field merge rules, older
  versions, and the brewstore:// link round-tripping through
  `BruURLCode`.
- `TapValidationHostTest` 41/41, `TapImportHostTest` 53/53,
  `TapDiffHostTest` 14/14, `TapStoreHostTest` 31/31 (incl.
  damaged-record preservation), `TapGitHubHostTest` 41/41
  (request building, response parsing, error mapping, full
  publish flow against a fake transport — no real GitHub calls),
  `TapIPAHostTest` 27/27 (synthetic IPAs: deflated/stored,
  .tipa, Assets.car-only, custom icon names, junk files).

### Honest gaps

- **Not verified on a real iPhone.** SwiftUI views are source
  proof + logic tests only. Devon to sign/install/test: project
  CRUD, IPA pick + autofill, preview, validation display,
  export share sheet, import by URL, QR scan into BrewStore.
- **GitHub publish is untested against live GitHub.** It needs
  Devon's token (repo scope). Request/response handling is
  fixture-tested; the real API round-trip (create repo, contents
  PUT, raw URL serving) still needs his on-device run.
- **Taproom does not host IPA binaries** — download URLs are the
  author's responsibility (e.g. GitHub release assets). Picked
  icons are hosted only via GitHub publish; a plain export omits
  local-only icons (validation warns).
- Assets.car-only app icons cannot be extracted (no .car
  decoder) — plain note, author supplies an icon.
- Screenshot width/height and iPhone/iPad grouping from imported
  sources are flattened (noted at import); older `versions`
  entries are preserved but not editable.
- Import reads JSON families only (native / AltStore-family /
  ESign list) — Scarlet and APT sources are not importable.
- `ipedle inspect` notes flat-namespace symbols (the
  `-undefined dynamic_lookup` workaround every ipeddle app here
  uses) — result OK, same as BrewStore.
