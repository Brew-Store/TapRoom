// ContentView.swift
//
// Taproom v1.0.0 — the project list: sources you're authoring,
// damaged records kept visible, import, settings.

import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var state: TapAppState
    @State private var showingImport = false
    @State private var importURLText = ""
    @State private var importError: String?
    @State private var importNotes: [String] = []
    @State private var showingImportNotes = false
    @State private var importedProjectID: String?
    @State private var isImporting = false
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if state.projects.isEmpty && state.damaged.isEmpty {
                    emptyState
                }
                if !state.projects.isEmpty {
                    Section {
                        ForEach(state.projects) { project in
                            NavigationLink(value: project.id) {
                                ProjectListRowView(project: project)
                                    .equatable()
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                state.deleteProject(id: state.projects[index].id)
                            }
                        }
                    } header: {
                        Text("Your sources")
                    } footer: {
                        Text("TapRoom builds the source file. Your IPA files stay hosted wherever you put them (for example GitHub releases) — TapRoom never hosts binaries, and BrewStore does the signing.")
                    }
                }
                if !state.damaged.isEmpty {
                    Section {
                        ForEach(state.damaged) { record in
                            VStack(alignment: .leading, spacing: 4) {
                                Label("Damaged project record",
                                      systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                    .font(.subheadline.weight(.semibold))
                                Text(record.reason)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                state.deleteDamaged(id: state.damaged[index].id)
                            }
                        }
                    } header: {
                        Text("Kept safe")
                    } footer: {
                        Text("These records could not be read, so TapRoom keeps them exactly as stored instead of dropping them. Swipe to delete one only if you are sure.")
                    }
                }
                if let saveError = state.saveError {
                    Section {
                        Label(saveError, systemImage: "exclamationmark.octagon.fill")
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("TapRoom")
            .navigationDestination(for: String.self) { projectID in
                ProjectView(projectID: projectID)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        importURLText = ""
                        importError = nil
                        showingImport = true
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .accessibilityLabel("Import existing source")
                    Button {
                        let project = TapProject(
                            title: "My Source",
                            identifier: TapProject.suggestedIdentifier(
                                forTitle: "My Source"))
                        let id = state.addProject(project)
                        path.append(id)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New source")
                }
            }
            .sheet(isPresented: $showingImport) {
                importSheet
            }
            .alert("Imported", isPresented: $showingImportNotes) {
                Button("Open it") {
                    if let importedProjectID {
                        path.append(importedProjectID)
                    }
                }
                Button("Later", role: .cancel) {}
            } message: {
                Text(importNotes.joined(separator: "\n\n"))
            }
            .onChange(of: state.pendingImportURL) { _, newValue in
                if let newValue {
                    importURLText = newValue
                    importError = nil
                    showingImport = true
                    state.pendingImportURL = nil
                }
            }
        }
        .taproomTint()
    }

    private var emptyState: some View {
        Section {
            VStack(spacing: 12) {
                Image(systemName: "spigot")
                    .font(.system(size: 44))
                    .foregroundStyle(TapTheme.amber)
                Text("Brew a source for BrewStore")
                    .font(.headline)
                Text("TapRoom is where you build, preview, check, and publish a BrewStore source from your phone. Tap + to start one, or import a source that already exists and edit it here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .listRowBackground(Color.clear)
        }
    }

    private var importSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://example.com/source.json",
                              text: $importURLText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Source URL")
                } footer: {
                    Text("Paste a BrewStore, AltStore-family, or ESign source URL. TapRoom fetches it and turns it into an editable project — fields TapRoom does not edit are kept and written back when you publish.")
                }
                if let importError {
                    Section {
                        Label(importError,
                              systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
                Section {
                    Button {
                        Task { await runImport() }
                    } label: {
                        if isImporting {
                            HStack {
                                ProgressView()
                                Text("Fetching…")
                            }
                        } else {
                            Text("Import source")
                        }
                    }
                    .disabled(isImporting
                              || importURLText.trimmingCharacters(
                                    in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle("Import Source")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingImport = false }
                }
            }
        }
        .taproomTint()
    }

    private func runImport() async {
        isImporting = true
        importError = nil
        do {
            let (id, notes, format) = try await state.importSource(
                from: importURLText)
            importedProjectID = id
            importNotes = ["Imported as a \(format) source."] + notes
            showingImport = false
            showingImportNotes = true
        } catch {
            importError = error.localizedDescription
        }
        isImporting = false
    }
}

/// Project list row, Equatable on rendered fields (v1.0.6) so
/// editing a 200-app project does not re-render this list per
/// keystroke.
private struct ProjectListRowView: View, Equatable {
    var project: TapProject

    static func == (lhs: ProjectListRowView, rhs: ProjectListRowView) -> Bool {
        let a = lhs.project, b = rhs.project
        return a.id == b.id && a.title == b.title && a.subtitle == b.subtitle
            && a.identifier == b.identifier && a.iconURL == b.iconURL
            && a.iconFileName == b.iconFileName
            && a.apps.count == b.apps.count && a.tweaks.count == b.tweaks.count
            && a.publishedURL == b.publishedURL
    }

    var body: some View {
        HStack(spacing: 12) {
            TapIconView(name: project.title, iconURL: project.iconURL,
                        iconFileName: project.iconFileName, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(project.title.isEmpty ? "Untitled source" : project.title)
                    .font(.headline)
                Text(project.subtitle.isEmpty
                     ? project.identifier
                     : project.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(summaryLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !project.publishedURL.isEmpty {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(TapTheme.amber)
                    .accessibilityLabel("Published")
            }
        }
        .padding(.vertical, 2)
    }

    private var summaryLine: String {
        var parts = ["\(project.apps.count) app\(project.apps.count == 1 ? "" : "s")"]
        if !project.tweaks.isEmpty {
            parts.append("\(project.tweaks.count) tweak\(project.tweaks.count == 1 ? "" : "s")")
        }
        if !project.publishedURL.isEmpty {
            parts.append("published")
        }
        return parts.joined(separator: " · ")
    }
}
