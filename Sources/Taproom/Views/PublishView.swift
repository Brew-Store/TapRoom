// PublishView.swift
//
// Taproom v1.0.0 — check & publish: validation problems stated
// plainly, source.json export (share / copy), GitHub publishing
// with a diff shown before overwriting a live source, and the
// brewstore:// add-source link + QR code for the result.

import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

struct PublishView: View {
    @EnvironmentObject private var state: TapAppState
    @Binding var project: TapProject

    @State private var isPublishing = false
    @State private var publishProgress = ""
    @State private var publishError: String?
    @State private var publishWarnings: [String] = []
    @State private var publishedURL: String?
    @State private var diffEntries: [TapDiffEntry]?
    @State private var diffError: String?
    @State private var isCheckingDiff = false
    @State private var showingPublishConfirm = false
    @State private var copiedWhat: String?
    @State private var confirmText = "This overwrites the live source.json."
    /// v1.0.6: validation + export JSON are computed once per
    /// project change, off the main thread (see TapPerf.swift).
    /// Before, computed properties re-ran validation several
    /// times per render and regenerated + rewrote source.json
    /// on every render — the Publish screen lag with 200+ apps.
    @State private var snapshot: TapPublishSnapshot?
    @State private var exportURL: URL?

    private var issues: [TapIssue] { snapshot?.issues ?? [] }
    private var errors: [TapIssue] { snapshot?.errors ?? [] }
    private var hasLocalIcons: Bool { snapshot?.hasLocalIcons ?? false }
    private var fingerprint: String {
        TapPublishSnapshot.fingerprint(project: project)
    }

    var body: some View {
        List {
            validationSection
            exportSection
            gitHubSection
            if !project.publishedURL.isEmpty {
                diffSection
                shareSection(url: project.publishedURL)
            } else if let publishedURL {
                shareSection(url: publishedURL)
            }
        }
        .navigationTitle("Check & Publish")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Publish over the live source?",
                            isPresented: $showingPublishConfirm,
                            titleVisibility: .visible) {
            Button("Publish") {
                Task { await publish() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmText)
        }
        .task(id: fingerprint) {
            await refreshSnapshot()
        }
    }

    /// Recompute the publish snapshot off-main when the project
    /// changes. First computation is immediate; later ones are
    /// debounced so typing in the owner/repo fields (which
    /// stamps modifiedAt) does not regenerate export JSON per
    /// keystroke. The previous snapshot stays on screen while
    /// the new one computes.
    private func refreshSnapshot() async {
        let current = project
        let target = fingerprint
        if snapshot?.fingerprint == target { return }
        if snapshot != nil {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, fingerprint == target else { return }
        }
        let made = await Task.detached(priority: .userInitiated) {
            let snap = TapPublishSnapshot.make(project: current)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("source.json")
            try? snap.exportData.write(to: url, options: .atomic)
            return (snap, url)
        }.value
        guard !Task.isCancelled else { return }
        snapshot = made.0
        exportURL = made.1
    }

    private func makeConfirmText() -> String {
        if let diffEntries {
            if diffEntries.isEmpty {
                return "The live source already matches this project. Publishing again changes nothing."
            }
            return "Changes since the live version:\n"
                + diffEntries.map { "• \($0.text)" }.joined(separator: "\n")
        }
        if let diffError {
            return "TapRoom could not fetch the live source to compare (\(diffError)). Publish anyway?"
        }
        return "This overwrites the live source.json."
    }

    // MARK: - Validation

    @ViewBuilder
    private var validationSection: some View {
        Section {
            if snapshot == nil {
                HStack {
                    ProgressView()
                    Text("Checking…")
                        .foregroundStyle(.secondary)
                }
            } else if issues.isEmpty {
                Label("No problems found — this source is ready.",
                      systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            } else {
                ForEach(issues) { issue in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: issue.severity == .error
                              ? "exclamationmark.octagon.fill"
                              : "exclamationmark.triangle.fill")
                            .foregroundStyle(issue.severity == .error
                                             ? .red : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(issue.subject)
                                .font(.subheadline.weight(.semibold))
                            Text(issue.message)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            Text("Checks")
        } footer: {
            if !errors.isEmpty {
                Text("Fix the errors before publishing to GitHub. Exporting the file is still allowed, but BrewStore would show the broken parts as-is.")
            } else if !issues.isEmpty {
                Text("Warnings do not block publishing — the source works, it just looks unfinished.")
            }
        }
    }

    // MARK: - Export

    @ViewBuilder
    private var exportSection: some View {
        Section {
            ShareLink(item: exportURL ?? Self.placeholderExportURL) {
                Label("Share source.json", systemImage: "square.and.arrow.up")
            }
            .disabled(exportURL == nil)
            Button {
                if let snapshot {
                    UIPasteboard.general.string = String(
                        data: snapshot.exportData, encoding: .utf8)
                    copiedWhat = "JSON copied"
                }
            } label: {
                Label("Copy JSON", systemImage: "doc.on.doc")
            }
            .disabled(snapshot == nil)
            if let copiedWhat {
                TapNote(text: copiedWhat)
            }
        } header: {
            Text("Export")
        } footer: {
            Text(hasLocalIcons
                 ? "One file that BrewStore reads natively and AltStore-family readers parse too. Icons picked on this phone are not in a plain export — publish to GitHub to host them, or set icon URLs."
                 : "One file that BrewStore reads natively and AltStore-family readers parse too. Host it anywhere public and share the URL.")
        }
    }

    private static var placeholderExportURL: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("source.json")
    }

    // MARK: - GitHub

    @ViewBuilder
    private var gitHubSection: some View {
        Section {
            if !TapKeychain.hasToken {
                NavigationLink {
                    SettingsView()
                } label: {
                    Label("Add your GitHub token in Settings",
                          systemImage: "key")
                }
                TapNote(text: "Publishing needs a GitHub personal access token with the “repo” scope. It is stored only in your Keychain.")
            } else {
                TapField(label: "GitHub owner (your username or org)",
                         text: $project.gitHubOwner,
                         placeholder: "your-username",
                         autocapitalization: .never)
                TapField(label: "Repo name",
                         text: $project.gitHubRepo,
                         placeholder: "my-source",
                         autocapitalization: .never)
                Button {
                    Task { await publishTapped() }
                } label: {
                    if isPublishing {
                        HStack {
                            ProgressView()
                            Text(publishProgress.isEmpty
                                 ? "Publishing…" : publishProgress)
                        }
                    } else {
                        Label(project.publishedURL.isEmpty
                              ? "Publish to GitHub" : "Republish to GitHub",
                              systemImage: "arrow.up.circle.fill")
                    }
                }
                .disabled(isPublishing || snapshot == nil || !errors.isEmpty
                          || project.gitHubOwner.trimmingCharacters(
                                in: .whitespaces).isEmpty
                          || project.gitHubRepo.trimmingCharacters(
                                in: .whitespaces).isEmpty)
                if !errors.isEmpty {
                    TapNote(text: "Publishing is blocked until the errors above are fixed.")
                }
                if let publishError {
                    Label(publishError,
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.footnote)
                }
                ForEach(publishWarnings, id: \.self) { warning in
                    Label(warning,
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.footnote)
                }
            }
        } header: {
            Text("Publish to GitHub")
        } footer: {
            Text("Creates the repo if it does not exist (public), uploads picked icons, commits source.json, and checks it actually landed on GitHub before calling it published. The result is a raw.githubusercontent.com source URL anyone can add.")
        }
    }

    private func publishTapped() async {
        publishError = nil
        // Exact check at tap time (once, not per render): the
        // snapshot can lag an edit by the debounce window, and
        // publishing must never slip past a real error.
        let current = project
        let exactErrors = await Task.detached(priority: .userInitiated) {
            TapValidation.errors(in: TapValidation.validate(project: current))
        }.value
        guard exactErrors.isEmpty else {
            await refreshSnapshotNow()
            publishError = "Publishing is blocked until the errors above are fixed."
            return
        }
        // Diff before overwriting a live source.
        if !project.publishedURL.isEmpty {
            await checkDiff()
            confirmText = makeConfirmText()
            showingPublishConfirm = true
        } else {
            await publish()
        }
    }

    private func refreshSnapshotNow() async {
        let current = project
        let made = await Task.detached(priority: .userInitiated) {
            TapPublishSnapshot.make(project: current)
        }.value
        snapshot = made
    }

    private func publish() async {
        guard let token = TapKeychain.loadToken() else {
            publishError = "No GitHub token saved. Add one in Settings."
            return
        }
        isPublishing = true
        publishError = nil
        publishWarnings = []
        publishProgress = "Starting…"
        do {
            let client = TapGitHubClient()
            let result = try await client.publish(
                project: project,
                owner: project.gitHubOwner,
                repo: project.gitHubRepo,
                iconFiles: await state.iconFiles(for: project),
                token: token,
                progress: { step in
                    Task { @MainActor in publishProgress = step }
                })
            // Only reached once source.json was read back from
            // GitHub and matched — never a false success.
            publishedURL = result.url
            publishWarnings = result.warnings
            project.publishedURL = result.url
            state.saveNow()
            publishProgress = ""
            await checkDiff()
        } catch {
            publishError = error.localizedDescription
            publishProgress = ""
        }
        isPublishing = false
    }

    // MARK: - Diff

    @ViewBuilder
    private var diffSection: some View {
        Section {
            Button {
                Task { await checkDiff() }
            } label: {
                if isCheckingDiff {
                    HStack {
                        ProgressView()
                        Text("Fetching the live source…")
                    }
                } else {
                    Label("Check what's changed", systemImage: "arrow.triangle.2.circlepath")
                }
            }
            .disabled(isCheckingDiff)
            if let diffError {
                Label(diffError, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.footnote)
            }
            if let diffEntries {
                if diffEntries.isEmpty {
                    Label("The live source matches this project.",
                          systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                        .font(.footnote)
                } else {
                    ForEach(diffEntries) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: diffIcon(entry.kind))
                                .foregroundStyle(diffColour(entry.kind))
                                .font(.footnote)
                            Text(entry.text)
                                .font(.footnote)
                        }
                    }
                }
            }
        } header: {
            Text("Live vs this project")
        } footer: {
            Text("Compares the published source with what you are about to overwrite it with.")
        }
    }

    private func diffIcon(_ kind: TapDiffEntry.Kind) -> String {
        switch kind {
        case .added: return "plus.circle.fill"
        case .removed: return "minus.circle.fill"
        case .changed: return "pencil.circle.fill"
        case .source: return "info.circle.fill"
        }
    }

    private func diffColour(_ kind: TapDiffEntry.Kind) -> Color {
        switch kind {
        case .added: return .green
        case .removed: return .red
        case .changed: return TapTheme.amber
        case .source: return .secondary
        }
    }

    private func checkDiff() async {
        guard !project.publishedURL.isEmpty,
              let url = URL(string: project.publishedURL) else { return }
        isCheckingDiff = true
        diffError = nil
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                diffError = "The live source answered \(http.statusCode)."
                diffEntries = nil
            } else if let entries = await Self.diffOffMain(
                        data: data, publishedURL: project.publishedURL,
                        current: project) {
                diffEntries = entries
            } else {
                diffError = "The live document could not be read as a source."
                diffEntries = nil
            }
        } catch {
            diffError = "Could not fetch the live source. (\(error.localizedDescription))"
            diffEntries = nil
        }
        isCheckingDiff = false
    }

    // MARK: - Share the published source

    @ViewBuilder
    private func shareSection(url: String) -> some View {
        let link = TapSourceJSON.brewStoreLink(forSourceURL: url)
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Source URL")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(url)
                    .font(.footnote)
                    .textSelection(.enabled)
            }
            Button {
                UIPasteboard.general.string = url
                copiedWhat = "Source URL copied"
            } label: {
                Label("Copy source URL", systemImage: "doc.on.doc")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Add-to-BrewStore link")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(link)
                    .font(.footnote)
                    .textSelection(.enabled)
            }
            Button {
                UIPasteboard.general.string = link
                copiedWhat = "BrewStore link copied"
            } label: {
                Label("Copy BrewStore link", systemImage: "link")
            }
            if let qr = Self.qrImage(for: link) {
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 180, height: 180)
                            .padding(12)
                            .background(.white,
                                        in: RoundedRectangle(cornerRadius: 16))
                        Text("Scan to add this source in BrewStore")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            if let linkURL = URL(string: link),
               UIApplication.shared.canOpenURL(linkURL) {
                Button {
                    UIApplication.shared.open(linkURL)
                } label: {
                    Label("Open in BrewStore", systemImage: "arrow.up.forward.app")
                }
            }
            if let copiedWhat {
                TapNote(text: copiedWhat)
            }
        } header: {
            Text("Share your source")
        }
    }

    /// Parse + diff off the main thread (a 200+ app live source
    /// is not main-thread work). Nil when the live document is
    /// not a readable source.
    private static func diffOffMain(data: Data, publishedURL: String,
                                    current: TapProject) async -> [TapDiffEntry]? {
        await Task.detached(priority: .userInitiated) {
            guard let live = TapImport.parse(data: data,
                                             sourceURL: publishedURL)
            else { return nil }
            return TapDiff.diff(live: live.project, current: current)
        }.value
    }

    private static var qrCache: [String: UIImage] = [:]

    static func qrImage(for text: String) -> UIImage? {
        // v1.0.6: cached — this runs in body, and regenerating a
        // QR image per render is pure waste.
        if let cached = qrCache[text] { return cached }
        let image = makeQRImage(for: text)
        if let image { qrCache[text] = image }
        return image
    }

    private static func makeQRImage(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(
            by: CGAffineTransform(scaleX: 12, y: 12))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent)
        else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
