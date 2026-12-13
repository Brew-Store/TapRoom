#!/usr/bin/env python3
"""Generate synthetic .ipa/.tipa fixtures for TapIPAHostTest.

Usage: make-ipa-fixtures.py <output-dir>
"""
import os
import plistlib
import sys
import zipfile

ICON_2X = b"\x89PNG\r\n\x1a\n" + b"ICON-2X-" + b"A" * 100
ICON_3X = b"\x89PNG\r\n\x1a\n" + b"ICON-3X-" + b"B" * 100
ICON_PLAIN = b"\x89PNG\r\n\x1a\n" + b"ICON-PLAIN-" + b"C" * 100


def info_plist(name="Fixture App", bundle="com.example.fixture",
               version="1.2.3", min_os="16.0", icon_files=None):
    plist = {
        "CFBundleDisplayName": name,
        "CFBundleName": name,
        "CFBundleIdentifier": bundle,
        "CFBundleShortVersionString": version,
        "MinimumOSVersion": min_os,
        "CFBundleExecutable": "Fixture",
    }
    if icon_files is not None:
        plist["CFBundleIcons"] = {
            "CFBundlePrimaryIcon": {"CFBundleIconFiles": icon_files}
        }
    return plistlib.dumps(plist, fmt=plistlib.FMT_BINARY)


def write_ipa(path, entries, compression=zipfile.ZIP_DEFLATED):
    with zipfile.ZipFile(path, "w", compression) as z:
        for name, data in entries:
            z.writestr(name, data)


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)

    # Normal app: deflated, @2x + @3x icons, full plist.
    write_ipa(os.path.join(out, "normal.ipa"), [
        ("Payload/Fixture.app/Info.plist",
         info_plist(icon_files=["AppIcon60x60"])),
        ("Payload/Fixture.app/AppIcon60x60@2x.png", ICON_2X),
        ("Payload/Fixture.app/AppIcon60x60@3x.png", ICON_3X),
        ("Payload/Fixture.app/Fixture", b"\xcf\xfa\xed\xfe" + b"\x00" * 500),
    ])

    # Stored (uncompressed) entries, plain icon only.
    write_ipa(os.path.join(out, "stored.tipa"), [
        ("Payload/Stored.app/Info.plist",
         info_plist(name="Stored App", bundle="com.example.stored",
                    version="2.0", min_os="17.0")),
        ("Payload/Stored.app/AppIcon60x60.png", ICON_PLAIN),
    ], compression=zipfile.ZIP_STORED)

    # Assets.car-only icon: no PNG to extract.
    write_ipa(os.path.join(out, "car-only.ipa"), [
        ("Payload/Car.app/Info.plist",
         info_plist(name="Car App", bundle="com.example.car", version="3.0")),
        ("Payload/Car.app/Assets.car", b"CAR!" + b"\x00" * 200),
    ])

    # No icon at all, no Assets.car.
    write_ipa(os.path.join(out, "no-icon.ipa"), [
        ("Payload/Bare.app/Info.plist",
         info_plist(name="Bare App", bundle="com.example.bare", version="0.1")),
    ])

    # Custom icon file name via CFBundleIconFiles.
    write_ipa(os.path.join(out, "custom-icon.ipa"), [
        ("Payload/Custom.app/Info.plist",
         info_plist(name="Custom", bundle="com.example.custom",
                    version="1.0", icon_files=["MyIcon"])),
        ("Payload/Custom.app/MyIcon@2x.png", ICON_2X),
        ("Payload/Custom.app/AppIcon60x60@3x.png", ICON_3X),
    ])

    # Not a zip at all.
    with open(os.path.join(out, "not-a-zip.ipa"), "wb") as f:
        f.write(b"this is definitely not a zip archive" * 10)

    # Zip without an .app.
    write_ipa(os.path.join(out, "no-app.ipa"), [
        ("readme.txt", b"hello"),
    ])

    print("fixtures written to", out)


if __name__ == "__main__":
    main()
