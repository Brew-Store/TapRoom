// TaproomApp.swift
//
// Taproom v1.0.1 — app entry point. The creator side of
// BrewStore: build, preview, validate, and publish a BrewStore
// source from the phone. No telemetry, no signing, no hosting.

import SwiftUI
import FilePickerFix

@main
struct TaproomApp: App {
    init() {
        // v1.0.1: install Taproom's own file-picker fix before any
        // picker can appear — copy-mode forcing + relocate
        // (Feather's fix) and the host-identity rewrite for
        // re-signed installs — so the IPA and icon pickers work
        // when Taproom itself is certificate-signed, with no
        // injected "fix file picker" tweak. Self-gating: on a
        // correctly-signed install (signed app ID == bundle ID)
        // the host-identity half does nothing. Same code path
        // BrewStore and ESign Clean ship.
        TapFilePickerFixInstall()
    }

    @StateObject private var state = TapAppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(state)
                .onOpenURL { url in
                    handleOpenURL(url)
                }
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.willResignActiveNotification)) { _ in
                    state.saveNow()
                }
        }
    }

    /// taproom://import?url=<source> prefills the import sheet;
    /// an opened .json file imports directly.
    private func handleOpenURL(_ url: URL) {
        if url.scheme?.lowercased() == "taproom" {
            if let components = URLComponents(
                url: url, resolvingAgainstBaseURL: false),
               let target = components.queryItems?
                   .first(where: { $0.name == "url" })?.value {
                state.pendingImportURL = target
            }
            return
        }
        if url.isFileURL {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                let name = url.lastPathComponent
                Task { _ = try? await state.importSource(
                    data: data, sourceURL: name) }
            }
        }
    }
}
