// swift-tools-version: 5.9
import PackageDescription

// TapRoom 1.0.2 — the creator side of BrewStore: build, preview,
// validate, and publish a BrewStore source from the phone.
// Built with ipeddle on Linux into an unsigned .ipa. Minimum iOS 17.0.
// No dependencies: the vendored code is BrewStore's own zip
// reading (ZipArchive / ZipInflate / CZlib, GPL-3.0, same owner)
// and the file-picker fix (FilePickerFix/, Feather GPL-3.0 +
// BrewStore's host-identity companion, ported v1.0.1).
let package = Package(
    name: "TapRoom",
    platforms: [.iOS("17.0")],
    products: [
        .executable(name: "TapRoom", targets: ["Taproom"]),
    ],
    targets: [
        // CZlib: tiny C wrapper around system zlib (copied from
        // BrewStore) for inflating zip entries when reading an
        // .ipa/.tipa the author picks.
        .target(
            name: "CZlib",
            path: "Sources/Taproom/CZlib",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedLibrary("z"),
            ]
        ),
        // FilePickerFix (v1.0.1): Taproom's own file-picker fix,
        // linked into the app itself so a certificate-signed
        // install needs no injected "fix file picker" tweak.
        // Two halves: FilePickerFix.m (Feather/RyukSign, GPL-3.0,
        // vendored via BrewStore) forces the picker into copy mode
        // + relocates picked files into tmp; HostIdentityFix.m
        // (BrewStore's own code) rewrites the picker's host
        // identifier to the signed app ID when a re-sign made them
        // disagree. ARC is forced on: the vendored file is ARC
        // code and must mean the same thing here. The header
        // declares TapFilePickerFixInstall(), called from
        // TaproomApp.init — an explicit call, not a constructor,
        // so the linker cannot drop the object as unreferenced.
        .target(
            name: "FilePickerFix",
            path: "Sources/Taproom/FilePickerFix",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(["-fobjc-arc"]),
            ],
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedFramework("UIKit"),
                .linkedFramework("Security"),
            ]
        ),
        .executableTarget(
            name: "Taproom",
            dependencies: ["CZlib", "FilePickerFix"],
            path: "Sources/Taproom",
            exclude: [
                // The CZlib and FilePickerFix C/ObjC targets live
                // inside the app target's directory; SwiftPM forbids
                // mixed-language targets, so they are excluded here
                // and built as their own targets.
                "CZlib",
                "FilePickerFix",
            ],
            linkerSettings: [
                .linkedFramework("UIKit"),
                // Keychain (GitHub token storage).
                .linkedFramework("Security"),
                // UTType for the .ipa/.tipa file picker.
                .linkedFramework("UniformTypeIdentifiers"),
                // PhotosPicker for icon images.
                .linkedFramework("PhotosUI"),
                // QR code for the brewstore:// add-source link.
                .linkedFramework("CoreImage"),
                // Icon thumbnail downsampling (v1.0.6 perf pass).
                .linkedFramework("ImageIO"),
                // Same workaround as the other ipeddle apps: a few
                // Swift runtime symbols aren't in this SDK's
                // libswiftCore.tbd; dyld resolves them at launch.
                .unsafeFlags(["-Xlinker", "-undefined", "-Xlinker", "dynamic_lookup"]),
            ]
        ),
    ]
)
