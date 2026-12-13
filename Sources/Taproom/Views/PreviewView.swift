// PreviewView.swift
//
// TapRoom v1.0.5 — the source preview, rebuilt to look EXACTLY
// like BrewStore's source viewer (Devon, 2026-12-12: "not the
// ENTIRE APP, just the part of the menu for previewing sources").
//
// Every layout value below is read from BrewStore's own view
// code (read-only reference, ~/workspace/brustore-131):
//   - BrewSourceDetailView.swift — the source page: insetGrouped
//     list, header row (56 icon, headline name + format badge,
//     caption URL), HTTP warning, Enabled toggle, "Apps (N)" /
//     "Tweaks (N)" sections, app rows (60 icon, headline name,
//     subheadline developer, caption version, gradient pill),
//     tweak rows (no icon, type badge, caption version +
//     description, Download pill), searchable, empty state.
//   - BruAppDetailView (TodayView.swift) — the app sheet:
//     ScrollView, spacing 20, header (72 icon, title3 bold name,
//     subheadline developer, caption version), Description →
//     Screenshots → About, info card, prominent Get/Pay button,
//     Close toolbar button.
//   - BruTweakDetailView (TweaksView.swift) — the tweak sheet.
//   - BruGetPayButton (BruPaymentSheet.swift) — pill metrics:
//     subheadline bold, h-pad 18 / v-pad 6, gradient, white,
//     corner radius 16; prominent form borderedProminent tinted
//     orange with creditcard.fill / arrow.down.circle.fill.
//   - BruAppIconView (Shared/BrewAppIconView.swift) — corner
//     radius size × 0.22, letter tile on the red→orange gradient
//     with a bold 0.42-size letter, no stroke.
//   - BrewModels.swift palette — red #FF3B30, orange #FF6A00,
//     gradient leading → trailing; ContentView tints the whole
//     app orange, so the preview subtree is tinted orange too.
// The decisions behind the pixels (name fallbacks, button
// label, badge, section presence, URL validity) live in
// TapPreviewRules, mirroring BrewStore's parser.
//
// Preview stays non-functional: buttons render as BrewStore's
// and tapping one shows a plain Preview note. The Enabled
// toggle and search are view-local, as in BrewStore they act
// on this page only. BrewStore's Refresh/Delete toolbar
// buttons and Last updated / error / refreshing rows are
// actions and transient fetch state, not source content, so
// they are not faked here. TapRoom's own chrome outside this
// page is unchanged.

import SwiftUI

/// BrewStore's palette (BrewModels.swift), for the preview only.
private enum BrewPreview {
    static let red = Color(red: 1.0, green: 0.23, blue: 0.19)    // #FF3B30
    static let orange = Color(red: 1.0, green: 0.42, blue: 0.0)  // #FF6A00
    static let gradient = LinearGradient(
        colors: [red, orange], startPoint: .leading, endPoint: .trailing)
}

/// BrewStore's badge (format / tweak type): caption2 bold,
/// h-pad 6, v-pad 2, orange 0.15 background, orange text,
/// corner radius 6.
private struct BrewPreviewBadge: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.caption2).bold()
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(BrewPreview.orange.opacity(0.15))
            .foregroundColor(BrewPreview.orange)
            .cornerRadius(6)
    }
}

/// BruAppIconView, replicated: real icon when there is one,
/// letter tile on the gradient otherwise (also while a remote
/// icon loads, as in BrewStore). A locally picked icon stands
/// in for the hosted copy publishing will create.
private struct BrewPreviewIconView: View {
    @EnvironmentObject private var state: TapAppState
    var name: String
    var iconURL: String = ""
    var iconFileName: String?
    var baseURL: URL?
    var size: CGFloat

    var body: some View {
        Group {
            if let image = state.iconImage(fileName: iconFileName, size: size) {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if let url = remoteURL {
                // v1.0.6: cached downsampled thumbnail instead of
                // AsyncImage's full-size decode per appearance;
                // letter tile while loading / on failure, as
                // BrewStore shows.
                TapRemoteIconView(url: url, size: size) { letterTile }
            } else {
                letterTile
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
    }

    private var remoteURL: URL? {
        let typed = iconURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return nil }
        return TapPreviewRules.resolvedURL(typed, base: baseURL)
    }

    private var letterTile: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22)
                .fill(BrewPreview.gradient)
            Text(String(name.prefix(1)).uppercased())
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundColor(.white)
        }
    }
}

/// The plain note a preview button tap shows instead of acting.
private struct PreviewNoteAlert: ViewModifier {
    @Binding var isPresented: Bool
    func body(content: Content) -> some View {
        content.alert("Preview", isPresented: $isPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("This is a preview of how the source will look in BrewStore. Nothing downloads or installs here.")
        }
    }
}

private extension View {
    func previewNoteAlert(isPresented: Binding<Bool>) -> some View {
        modifier(PreviewNoteAlert(isPresented: isPresented))
    }
}

// MARK: - Source page (BrewSourceDetailView)

struct PreviewView: View {
    var project: TapProject

    @State private var searchText = ""
    @State private var detailApp: TapApp?
    @State private var detailTweak: TapTweak?
    @State private var enabled = true
    @State private var showingPreviewNote = false

    // v1.0.6: row models are built once here. The project is a
    // snapshot taken when the preview is pushed, so they cannot
    // go stale; before, every render re-derived every row's
    // name/button/URL state and re-filtered with lowercasing.
    private let appRows: [TapPreviewAppRow]
    private let tweakRows: [TapPreviewTweakRow]
    private let sourceName: String
    private let sourceURLString: String?
    private let baseURL: URL?

    init(project: TapProject) {
        self.project = project
        let urlString = TapPreviewRules.sourceURLString(project)
        let base = urlString.flatMap { URL(string: $0) }
        self.sourceURLString = urlString
        self.baseURL = base
        self.sourceName = TapPreviewRules.sourceDisplayName(project)
        // Cached by project fingerprint: SwiftUI may construct
        // this destination view while the project list renders,
        // and building 300 row models must not ride along with
        // every keystroke in an editor underneath.
        let rows = TapPreviewRowCache.rows(project: project, base: base)
        self.appRows = rows.apps
        self.tweakRows = rows.tweaks
    }

    var body: some View {
        let filteredApps = TapPreviewRules.filteredAppRows(appRows, search: searchText)
        let filteredTweaks = TapPreviewRules.filteredTweakRows(tweakRows, search: searchText)
        return List {
            Section {
                HStack(spacing: 12) {
                    BrewPreviewIconView(name: sourceName,
                                        iconURL: project.iconURL,
                                        iconFileName: project.iconFileName,
                                        baseURL: baseURL, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(sourceName).font(.headline).lineLimit(1)
                            BrewPreviewBadge(text: TapPreviewRules.formatBadge)
                        }
                        if let sourceURLString {
                            Text(sourceURLString)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                if TapPreviewRules.isHTTP(sourceURLString) {
                    Text("HTTP — not encrypted. Anyone on the same network can see what you download from this source.")
                        .font(.subheadline)
                        .foregroundColor(.orange)
                }
                Toggle("Enabled", isOn: $enabled)
                    .buttonStyle(.borderless)
            }
            if filteredApps.isEmpty && filteredTweaks.isEmpty {
                Section {
                    Text(TapPreviewRules.emptyStateText(
                        searching: !searchText
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .isEmpty))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            } else {
                if !filteredApps.isEmpty {
                    Section(header: Text("Apps (\(filteredApps.count))")) {
                        ForEach(filteredApps) { row in
                            PreviewAppRowView(
                                row: row, baseURL: baseURL,
                                onTap: { detailApp = row.app },
                                onPill: { showingPreviewNote = true })
                                .equatable()
                        }
                    }
                }
                if !filteredTweaks.isEmpty {
                    Section(header: Text("Tweaks (\(filteredTweaks.count))")) {
                        ForEach(filteredTweaks) { row in
                            PreviewTweakRowView(
                                row: row,
                                onTap: { detailTweak = row.tweak },
                                onDownload: { showingPreviewNote = true })
                                .equatable()
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(sourceName)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search this source")
        .tint(BrewPreview.orange)
        .sheet(item: $detailApp) { app in
            PreviewAppDetail(app: app, sourceName: sourceName, baseURL: baseURL)
        }
        .sheet(item: $detailTweak) { tweak in
            PreviewTweakDetail(tweak: tweak, sourceName: sourceName, baseURL: baseURL)
        }
        .previewNoteAlert(isPresented: $showingPreviewNote)
    }

}

/// One preview app row. Layout values are BrewStore's exactly
/// (see header); Equatable on the row model so unchanged rows
/// are skipped when the list re-renders (v1.0.6).
private struct PreviewAppRowView: View, Equatable {
    var row: TapPreviewAppRow
    var baseURL: URL?
    var onTap: () -> Void
    var onPill: () -> Void

    static func == (lhs: PreviewAppRowView, rhs: PreviewAppRowView) -> Bool {
        lhs.row == rhs.row && lhs.baseURL == rhs.baseURL
    }

    var body: some View {
        HStack(spacing: 12) {
            Button { onTap() } label: {
                HStack(spacing: 12) {
                    BrewPreviewIconView(name: row.displayName,
                                        iconURL: row.app.iconURL,
                                        iconFileName: row.app.iconFileName,
                                        baseURL: baseURL, size: 60)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.displayName)
                            .font(.headline).lineLimit(1)
                        Text(row.developerName)
                            .font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                        if !row.version.isEmpty {
                            Text("Version \(row.version)")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)
            // BruGetPayButton's row form. A fresh BrewStore user
            // has nothing purchased or in the library, so Get /
            // price / Pay is the state the preview shows.
            Button(row.buttonLabel) { onPill() }
                .font(.subheadline).bold()
                .padding(.horizontal, 18).padding(.vertical, 6)
                .background(BrewPreview.gradient)
                .foregroundColor(.white)
                .cornerRadius(16)
                .disabled(row.downloadDisabled)
        }
        .padding(.vertical, 4)
    }
}

/// One preview tweak row, BrewStore's layout exactly.
private struct PreviewTweakRowView: View, Equatable {
    var row: TapPreviewTweakRow
    var onTap: () -> Void
    var onDownload: () -> Void

    static func == (lhs: PreviewTweakRowView, rhs: PreviewTweakRowView) -> Bool {
        lhs.row == rhs.row
    }

    var body: some View {
        HStack(spacing: 12) {
            Button { onTap() } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(row.displayName)
                            .font(.headline).lineLimit(1)
                        BrewPreviewBadge(text: row.badge)
                    }
                    if !row.version.isEmpty {
                        Text(row.version)
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if !row.tweakDescription.isEmpty {
                        Text(row.tweakDescription)
                            .font(.caption).foregroundColor(.secondary).lineLimit(2)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            if !row.hasDownload {
                Text("No download")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Button("Download") { onDownload() }
                    .font(.subheadline).bold()
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(BrewPreview.gradient)
                    .foregroundColor(.white)
                    .cornerRadius(14)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - App detail sheet (BruAppDetailView)

struct PreviewAppDetail: View {
    var app: TapApp
    var sourceName: String
    var baseURL: URL?

    @Environment(\.dismiss) private var dismiss
    @State private var showingPreviewNote = false

    private var descriptionText: String {
        TapPreviewRules.descriptionText(app)
    }
    private var aboutText: String {
        TapPreviewRules.aboutText(app)
    }
    private var screenshotURLs: [URL] {
        TapPreviewRules.screenshotURLs(app, base: baseURL)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    // BrewStore's section order: header →
                    // Description → Screenshots → About → info
                    // rows → Get.
                    if !descriptionText.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Description").font(.headline)
                            Text(descriptionText)
                                .font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    if !screenshotURLs.isEmpty {
                        screenshotsGallery
                    }
                    if !aboutText.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("About").font(.headline)
                            Text(aboutText)
                                .font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    infoRows
                    getButton
                }
                .padding()
            }
            .navigationTitle(TapPreviewRules.appDisplayName(app))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .tint(BrewPreview.orange)
        .previewNoteAlert(isPresented: $showingPreviewNote)
    }

    private var header: some View {
        HStack(spacing: 14) {
            BrewPreviewIconView(name: TapPreviewRules.appDisplayName(app),
                                iconURL: app.iconURL,
                                iconFileName: app.iconFileName,
                                baseURL: baseURL, size: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text(TapPreviewRules.appDisplayName(app))
                    .font(.title3).bold().lineLimit(2)
                Text(app.developerName)
                    .font(.subheadline).foregroundColor(.secondary)
                if !app.version.isEmpty {
                    Text("Version \(app.version)")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
        }
    }

    private var screenshotsGallery: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Screenshots").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    // Enumerated by index, as BrewStore does: the
                    // same screenshot URL may be listed twice.
                    ForEach(Array(screenshotURLs.enumerated()), id: \.offset) { _, url in
                        PreviewScreenshotView(url: url)
                    }
                }
            }
        }
    }

    private var infoRows: some View {
        VStack(spacing: 0) {
            ForEach(TapPreviewRules.infoRows(app, sourceName: sourceName),
                    id: \.label) { row in
                HStack {
                    Text(row.label).foregroundColor(.secondary)
                    Spacer()
                    Text(row.value).lineLimit(1)
                }
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(12)
    }

    /// BruGetPayButton's prominent form.
    private var getButton: some View {
        Button {
            showingPreviewNote = true
        } label: {
            if TapPreviewRules.isPaid(app) {
                Label(TapPreviewRules.buttonLabel(app),
                      systemImage: "creditcard.fill")
                    .frame(maxWidth: .infinity)
            } else {
                Label("Get", systemImage: "arrow.down.circle.fill")
                    .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(BrewPreview.orange)
        .disabled(TapPreviewRules.downloadURL(app.downloadURL, base: baseURL) == nil)
    }
}

/// BruScreenshotView, replicated: fixed 320 height, width from
/// the image's own aspect, loading/failure tiles at 180 × 320,
/// secondary 0.08 background, corner radius 12.
private struct PreviewScreenshotView: View {
    let url: URL

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFit()
                    .frame(height: 320)
                    .background(Color.secondary.opacity(0.08))
                    .cornerRadius(12)
            case .failure:
                VStack(spacing: 8) {
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundColor(.secondary)
                    Text("Couldn't load")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(width: 180, height: 320)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(12)
            case .empty:
                ProgressView()
                    .frame(width: 180, height: 320)
                    .background(Color.secondary.opacity(0.08))
                    .cornerRadius(12)
            @unknown default:
                ProgressView()
                    .frame(width: 180, height: 320)
                    .background(Color.secondary.opacity(0.08))
                    .cornerRadius(12)
            }
        }
    }
}

// MARK: - Tweak detail sheet (BruTweakDetailView)

struct PreviewTweakDetail: View {
    var tweak: TapTweak
    var sourceName: String
    var baseURL: URL?

    @Environment(\.dismiss) private var dismiss
    @State private var showingPreviewNote = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(TapPreviewRules.tweakDisplayName(tweak))
                                .font(.title3).bold()
                            BrewPreviewBadge(
                                text: TapPreviewRules.tweakBadge(tweak, base: baseURL))
                        }
                        if !tweak.version.isEmpty {
                            Text("Version \(tweak.version)")
                                .font(.subheadline).foregroundColor(.secondary)
                        }
                        if !sourceName.isEmpty {
                            Text("From \(sourceName)")
                                .font(.subheadline).foregroundColor(.secondary)
                        }
                        if let size = tweak.sizeBytes, size > 0 {
                            Text(ByteCountFormatter.string(
                                fromByteCount: size, countStyle: .file))
                                .font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    if !tweak.tweakDescription.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("About").font(.headline)
                            Text(tweak.tweakDescription)
                                .font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    if TapPreviewRules.downloadURL(tweak.downloadURL, base: baseURL) != nil {
                        Button {
                            showingPreviewNote = true
                        } label: {
                            Label("Download", systemImage: "arrow.down.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(BrewPreview.orange)
                    }
                }
                .padding()
            }
            .navigationTitle("Tweak")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .tint(BrewPreview.orange)
        .previewNoteAlert(isPresented: $showingPreviewNote)
    }
}

/// Last few previews' row models, keyed by project fingerprint
/// (id + modifiedAt + counts, the same identity the publish
/// snapshot uses). Any edit stamps modifiedAt, so a stale entry
/// can never be served for changed content.
private enum TapPreviewRowCache {
    private static let lock = NSLock()
    private static var entries: [String: (apps: [TapPreviewAppRow],
                                          tweaks: [TapPreviewTweakRow])] = [:]
    private static var order: [String] = []

    static func rows(project: TapProject, base: URL?)
        -> (apps: [TapPreviewAppRow], tweaks: [TapPreviewTweakRow]) {
        let key = TapPublishSnapshot.fingerprint(project: project)
            + "|" + (base?.absoluteString ?? "")
        lock.lock()
        if let hit = entries[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let built = (apps: TapPreviewRules.appRows(project.apps, base: base),
                     tweaks: TapPreviewRules.tweakRows(project.tweaks, base: base))
        lock.lock()
        entries[key] = built
        order.append(key)
        while order.count > 4 {
            entries.removeValue(forKey: order.removeFirst())
        }
        lock.unlock()
        return built
    }
}
