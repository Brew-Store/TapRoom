# TapRoom

**Where you brew what BrewStore serves.**

BrewStore consumes sources. TapRoom is the creator side: build,
preview, check, and publish a BrewStore source entirely from
your phone.

- **Author** a source: name, subtitle, description, icon,
  identifier, website, tint colour.
- **Add apps** by picking an `.ipa`/`.tipa` — bundle ID, version,
  name, minimum iOS, size, and icon are read out of the file —
  or type everything in manually. Free, paid (external or in-app
  checkout, unlock codes), and Patreon apps with tiers are all
  supported, emitting exactly the fields BrewStore reads.
- **Add tweaks** for BrewStore's Tweaks tab.
- **Preview** the source the way BrewStore renders it, app pages
  and screenshot galleries included.
- **Check** before you publish: duplicate bundle ID + version
  (the bug that makes rows vanish), missing download URLs, paid
  apps with nowhere to pay, and more — stated plainly.
- **Publish** to a GitHub repo you own with your own token
  (Keychain only), with a diff shown before overwriting a live
  source. Or export `source.json` and host it anywhere.
- **Import** an existing BrewStore / AltStore-family / ESign
  source by URL and edit it here; fields TapRoom doesn't edit
  are preserved and written back.
- **Share** the result with a `brewstore://` add-source link
  and QR code.

The generated `source.json` is dual-format: BrewStore reads it
natively, AltStore-family readers parse it too.

TapRoom does not host your IPA files (you supply download URLs,
for example GitHub release assets) and does not sign apps —
BrewStore does the signing. No telemetry.

Minimum iOS 17.0. Free software under the GNU General Public
License v3.0 — see [LICENSE](LICENSE).
