// ProjectView.swift
//
// Taproom v1.0.0 — one source project: details, apps, tweaks,
// preview, check & publish. Apps can be added from a picked
// .ipa/.tipa (metadata + icon read out of the file) or manually.

import SwiftUI
import UniformTypeIdentifiers

struct ProjectView: View {
    @EnvironmentObject private var state: TapAppState
    @Environment(\.dismiss) private var dismiss
    let projectID: String

    @State private var showingIPAPicker = false
    @State private var ipaNote: String?
    @State private var showingIPANote = false
    @State private var editAppID: String?
    @State private var editTweakID: String?
    @State private var confirmingDelete = false

    var body: some View {
        Group {
            if let binding = state.projectBinding(id: projectID) {
                projectList(binding)
            } else {
                ContentUnavailableView(
                    "Source gone",
                    systemImage: "questionmark.folder",
                    description: Text("This source no longer exists."))
            }
        }
    }

    @ViewBuilder
    private func projectList(_ project: Binding<TapProject>) -> some View {
        List {
            Section {
                HStack(spacing: 14) {
                    TapIconView(name: project.wrappedValue.title,
                                iconURL: project.wrappedValue.iconURL,
                                iconFileName: project.wrappedValue.iconFileName,
                                size: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.wrappedValue.title.isEmpty
                             ? "Untitled source" : project.wrappedValue.title)
                            .font(.title3.weight(.bold))
                        if !project.wrappedValue.subtitle.isEmpty {
                            Text(project.wrappedValue.subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Text(project.wrappedValue.identifier)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                NavigationLink {
                    SourceDetailsView(project: project)
                } label: {
                    Label("Source details", systemImage: "info.circle")
                }
                NavigationLink {
                    PreviewView(project: project.wrappedValue)
                } label: {
                    Label("Preview in BrewStore style", systemImage: "eye")
                }
                NavigationLink {
                    PublishView(project: project)
                } label: {
                    Label("Check & publish", systemImage: "checkmark.seal")
                }
            }

            Section {
                ForEach(project.wrappedValue.apps) { app in
                    ProjectAppRowView(app: app) { editAppID = app.id }
                        .equatable()
                }
                .onDelete { offsets in
                    deleteApps(project, offsets: offsets)
                }
                .onMove { source, destination in
                    project.wrappedValue.apps.move(
                        fromOffsets: source, toOffset: destination)
                }
                Menu {
                    Button {
                        showingIPAPicker = true
                    } label: {
                        Label("From an .ipa / .tipa file",
                              systemImage: "doc.badge.plus")
                    }
                    Button {
                        var app = TapApp()
                        app.versionDate = Date()
                        project.wrappedValue.apps.append(app)
                        editAppID = app.id
                    } label: {
                        Label("Add manually", systemImage: "square.and.pencil")
                    }
                } label: {
                    Label("Add app", systemImage: "plus.circle.fill")
                        .foregroundStyle(TapTheme.amber)
                }
            } header: {
                Text("Apps (\(project.wrappedValue.apps.count))")
            } footer: {
                Text("Adding from a file reads the bundle ID, version, name, minimum iOS, size, and icon out of the app. You still supply the download URL — TapRoom does not host IPA files.")
            }

            Section {
                ForEach(project.wrappedValue.tweaks) { tweak in
                    ProjectTweakRowView(tweak: tweak) { editTweakID = tweak.id }
                        .equatable()
                }
                .onDelete { offsets in
                    deleteTweaks(project, offsets: offsets)
                }
                .onMove { source, destination in
                    project.wrappedValue.tweaks.move(
                        fromOffsets: source, toOffset: destination)
                }
                Button {
                    let tweak = TapTweak()
                    project.wrappedValue.tweaks.append(tweak)
                    editTweakID = tweak.id
                } label: {
                    Label("Add tweak", systemImage: "plus.circle.fill")
                        .foregroundStyle(TapTheme.amber)
                }
            } header: {
                Text("Tweaks (\(project.wrappedValue.tweaks.count))")
            } footer: {
                Text("Tweaks are a BrewStore-native feature; AltStore-family readers ignore them. In BrewStore they only inject into apps the user picks — never system-wide.")
            }

            Section {
                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    Label("Delete this source project", systemImage: "trash")
                }
            }
        }
        .navigationTitle(project.wrappedValue.title.isEmpty
                         ? "Source" : project.wrappedValue.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            EditButton()
        }
        .fileImporter(isPresented: $showingIPAPicker,
                      allowedContentTypes: Self.ipaTypes,
                      allowsMultipleSelection: false) { result in
            handleIPAPick(result, project: project)
        }
        .alert("About that file", isPresented: $showingIPANote) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ipaNote ?? "")
        }
        .navigationDestination(item: $editAppID) { appID in
            if let appBinding = appBinding(project, appID: appID) {
                AppEditorView(app: appBinding)
            }
        }
        .navigationDestination(item: $editTweakID) { tweakID in
            if let tweakBinding = tweakBinding(project, tweakID: tweakID) {
                TweakEditorView(tweak: tweakBinding)
            }
        }
        .confirmationDialog("Delete this source project?",
                            isPresented: $confirmingDelete,
                            titleVisibility: .visible) {
            Button("Delete project", role: .destructive) {
                state.deleteProject(id: projectID)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The project and its picked icons are removed from TapRoom. Anything already published stays published.")
        }
    }

    private static var ipaTypes: [UTType] {
        var types: [UTType] = []
        if let ipa = UTType(filenameExtension: "ipa") { types.append(ipa) }
        if let tipa = UTType("com.speakthepeak.taproom.tipa") {
            types.append(tipa)
        } else if let tipa = UTType(filenameExtension: "tipa") {
            types.append(tipa)
        }
        return types.isEmpty ? [.data] : types
    }

    // MARK: - Mutations

    private func deleteApps(_ project: Binding<TapProject>,
                            offsets: IndexSet) {
        for index in offsets {
            state.deleteIcon(
                fileName: project.wrappedValue.apps[index].iconFileName)
        }
        project.wrappedValue.apps.remove(atOffsets: offsets)
    }

    private func deleteTweaks(_ project: Binding<TapProject>,
                              offsets: IndexSet) {
        for index in offsets {
            state.deleteIcon(
                fileName: project.wrappedValue.tweaks[index].iconFileName)
        }
        project.wrappedValue.tweaks.remove(atOffsets: offsets)
    }

    private func appBinding(_ project: Binding<TapProject>,
                            appID: String) -> Binding<TapApp>? {
        guard let index = project.wrappedValue.apps
            .firstIndex(where: { $0.id == appID }) else { return nil }
        return Binding(
            get: {
                project.wrappedValue.apps.indices.contains(index)
                    ? project.wrappedValue.apps[index] : TapApp()
            },
            set: { newValue in
                guard project.wrappedValue.apps.indices.contains(index)
                else { return }
                project.wrappedValue.apps[index] = newValue
            })
    }

    private func tweakBinding(_ project: Binding<TapProject>,
                              tweakID: String) -> Binding<TapTweak>? {
        guard let index = project.wrappedValue.tweaks
            .firstIndex(where: { $0.id == tweakID }) else { return nil }
        return Binding(
            get: {
                project.wrappedValue.tweaks.indices.contains(index)
                    ? project.wrappedValue.tweaks[index] : TapTweak()
            },
            set: { newValue in
                guard project.wrappedValue.tweaks.indices.contains(index)
                else { return }
                project.wrappedValue.tweaks[index] = newValue
            })
    }

    private func handleIPAPick(_ result: Result<[URL], Error>,
                               project: Binding<TapProject>) {
        switch result {
        case .failure(let error):
            ipaNote = "The file could not be picked: \(error.localizedDescription)"
            showingIPANote = true
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let info = TapIPA.read(from: url)
            var app = TapApp()
            app.name = info.displayName
            app.bundleID = info.bundleID
            app.version = info.version
            app.versionDate = Date()
            app.minimumOSVersion = info.minimumOSVersion
            app.sizeBytes = info.sizeBytes > 0 ? info.sizeBytes : nil
            if let iconPNG = info.iconPNG {
                app.iconFileName = state.saveIcon(iconPNG)
            }
            project.wrappedValue.apps.append(app)
            editAppID = app.id
            if let note = info.note {
                ipaNote = note + "\n\nThe app was added with what TapRoom could read — fill in the download URL (where the file is hosted) in the editor."
                showingIPANote = true
            }
        }
    }
}

/// Editor app row. Equatable on the rendered fields (v1.0.6):
/// typing in an editor republishes the project, and without
/// this every one of 200+ rows re-rendered per keystroke.
private struct ProjectAppRowView: View, Equatable {
    var app: TapApp
    var onTap: () -> Void

    static func == (lhs: ProjectAppRowView, rhs: ProjectAppRowView) -> Bool {
        let a = lhs.app, b = rhs.app
        return a.id == b.id && a.name == b.name && a.bundleID == b.bundleID
            && a.version == b.version && a.iconURL == b.iconURL
            && a.iconFileName == b.iconFileName
            && a.paymentKind == b.paymentKind && a.price == b.price
            && a.currency == b.currency
    }

    var body: some View {
        Button { onTap() } label: {
            HStack(spacing: 12) {
                TapIconView(name: app.name, iconURL: app.iconURL,
                            iconFileName: app.iconFileName, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name.isEmpty ? "Unnamed app" : app.name)
                        .font(.headline)
                    Text("\(app.bundleID.isEmpty ? "no bundle ID" : app.bundleID) · \(app.version.isEmpty ? "no version" : app.version)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                TapPricePill(text: app.buttonText)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }
}

private struct ProjectTweakRowView: View, Equatable {
    var tweak: TapTweak
    var onTap: () -> Void

    static func == (lhs: ProjectTweakRowView, rhs: ProjectTweakRowView) -> Bool {
        let a = lhs.tweak, b = rhs.tweak
        return a.id == b.id && a.name == b.name && a.bundleID == b.bundleID
            && a.version == b.version && a.iconURL == b.iconURL
            && a.iconFileName == b.iconFileName && a.type == b.type
    }

    var body: some View {
        Button { onTap() } label: {
            HStack(spacing: 12) {
                TapIconView(name: tweak.name, iconURL: tweak.iconURL,
                            iconFileName: tweak.iconFileName, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tweak.name.isEmpty ? "Unnamed tweak" : tweak.name)
                        .font(.headline)
                    Text("\(tweak.bundleID.isEmpty ? "no bundle ID" : tweak.bundleID) · \(tweak.version.isEmpty ? "no version" : tweak.version)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if !tweak.type.isEmpty {
                    Text(tweak.type.uppercased())
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(TapTheme.amber.opacity(0.18), in: Capsule())
                        .foregroundStyle(TapTheme.deepCopper)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }
}
