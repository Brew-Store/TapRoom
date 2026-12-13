// TapAppState.swift
//
// Taproom v1.0.0 — app state: the project list (backed by
// TapStore under Documents/Taproom/), damaged records kept
// visible, debounced saves, and the small helpers views need
// (bindings into the list, icon files, import).
//
// SwiftUI-facing only; all persistence logic lives in TapStore
// (Foundation-only, host-tested).

import Foundation
import SwiftUI
import ImageIO

@MainActor
final class TapAppState: ObservableObject {
    @Published var contents: TapStoreContents {
        didSet { scheduleSave() }
    }
    /// Plain save-failure message for the UI, nil when saving works.
    @Published var saveError: String?
    /// Set when a taproom://import link or an opened .json file
    /// asks to import a source; ContentView presents the sheet.
    @Published var pendingImportURL: String?

    let store: TapStore
    private var saveTask: Task<Void, Never>?
    /// v1.0.6 save sequencing: debounced saves encode+write off
    /// the main thread; generations (enforced in TapStore) keep
    /// a slow older save from overwriting a newer flush.
    private var saveGeneration: Int64 = 0
    private var saveInFlight = false
    private var pendingSave: (contents: TapStoreContents, generation: Int64)?
    /// Downsampled icon thumbnails, keyed "fileName@pixels".
    /// Before v1.0.6 every row render re-read its icon file
    /// from disk and decoded it full-size.
    private let iconCache = NSCache<NSString, UIImage>()

    init(store: TapStore = TapStore()) {
        self.store = store
        self.contents = store.load()
        iconCache.countLimit = 600
    }

    var projects: [TapProject] { contents.projects }
    var damaged: [TapDamagedRecord] { contents.damaged }

    // MARK: - Saving

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.enqueueSave()
        }
    }

    /// Debounced save, off the main thread. Coalesces: while a
    /// save is in flight only the newest snapshot is kept, and
    /// it runs as soon as the current one lands. Still durable
    /// — resign-active/add/delete/publish flush via saveNow().
    private func enqueueSave() {
        saveGeneration += 1
        let snapshot = contents
        let generation = saveGeneration
        if saveInFlight {
            pendingSave = (snapshot, generation)
            return
        }
        startSave(snapshot, generation: generation)
    }

    private func startSave(_ snapshot: TapStoreContents, generation: Int64) {
        saveInFlight = true
        let store = self.store
        Task.detached(priority: .utility) { [weak self] in
            let error = store.save(snapshot, generation: generation)
            await self?.finishSave(error: error)
        }
    }

    private func finishSave(error: String?) {
        saveInFlight = false
        if let pending = pendingSave {
            pendingSave = nil
            startSave(pending.contents, generation: pending.generation)
            return
        }
        saveError = error
    }

    /// Synchronous flush for durability points (resign active,
    /// add/delete, publish). Bumps the generation so any older
    /// background save still in flight is dropped by TapStore
    /// instead of overwriting this newer write.
    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        pendingSave = nil
        saveGeneration += 1
        saveError = store.save(contents, generation: saveGeneration)
    }

    // MARK: - Project CRUD

    @discardableResult
    func addProject(_ project: TapProject) -> String {
        contents.projects.append(project)
        saveNow()
        return project.id
    }

    func deleteProject(id: String) {
        if let project = contents.projects.first(where: { $0.id == id }) {
            deleteIcons(of: project)
        }
        contents.projects.removeAll { $0.id == id }
        saveNow()
    }

    func deleteDamaged(id: String) {
        contents.damaged.removeAll { $0.id == id }
        saveNow()
    }

    private func deleteIcons(of project: TapProject) {
        var names: [String] = []
        if let name = project.iconFileName { names.append(name) }
        names += project.apps.compactMap { $0.iconFileName }
        names += project.tweaks.compactMap { $0.iconFileName }
        for name in names { store.deleteIcon(fileName: name) }
    }

    func project(id: String) -> TapProject? {
        contents.projects.first { $0.id == id }
    }

    /// Binding into the project list for editors. Index-based with
    /// bounds guards; projects are never reordered in the UI, and
    /// deletion pops navigation before it can dangle.
    func projectBinding(id: String) -> Binding<TapProject>? {
        guard let index = contents.projects.firstIndex(where: { $0.id == id })
        else { return nil }
        return Binding(
            get: { [weak self] in
                guard let self, self.contents.projects.indices.contains(index)
                else { return TapProject() }
                return self.contents.projects[index]
            },
            set: { [weak self] newValue in
                guard let self, self.contents.projects.indices.contains(index)
                else { return }
                var updated = newValue
                updated.modifiedAt = Date()
                self.contents.projects[index] = updated
            })
    }

    // MARK: - Icons

    /// Cached, downsampled thumbnail for a picked icon. The
    /// file is read and decoded once per size bucket; row
    /// renders after that are a cache lookup. `size` is the
    /// display size in points; thumbnails are decoded at 3x
    /// (capped) so they stay crisp without full-size decodes.
    func iconImage(fileName: String?, size: CGFloat = 60) -> UIImage? {
        guard let fileName else { return nil }
        let pixels = min(max(Int(size * 3), 48), 216)
        let key = "\(fileName)@\(pixels)" as NSString
        if let cached = iconCache.object(forKey: key) { return cached }
        guard let data = store.iconData(fileName: fileName),
              let image = Self.thumbnail(data: data, maxPixels: pixels)
        else { return nil }
        iconCache.setObject(image, forKey: key)
        return image
    }

    static func thumbnail(data: Data, maxPixels: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let cgImage = CGImageSourceCreateThumbnailAtIndex(
               source, 0, options as CFDictionary) {
            return UIImage(cgImage: cgImage)
        }
        return UIImage(data: data)
    }

    private func evictIconCache(fileName: String?) {
        guard let fileName else { return }
        for pixels in [48, 144, 156, 168, 180, 192, 216] {
            iconCache.removeObject(forKey: "\(fileName)@\(pixels)" as NSString)
        }
    }

    /// Store picked/extracted icon bytes; returns the file name.
    func saveIcon(_ png: Data) -> String? {
        store.saveIcon(png)
    }

    func deleteIcon(fileName: String?) {
        guard let fileName else { return }
        evictIconCache(fileName: fileName)
        store.deleteIcon(fileName: fileName)
    }

    /// Every local icon a project references, for GitHub
    /// publish. Reads happen off the main thread (a huge
    /// source can reference hundreds of icon files).
    func iconFiles(for project: TapProject) async -> [(name: String, data: Data)] {
        let store = self.store
        return await Task.detached(priority: .utility) {
            Self.readIconFiles(for: project, store: store)
        }.value
    }

    private nonisolated static func readIconFiles(
        for project: TapProject, store: TapStore
    ) -> [(name: String, data: Data)] {
        var names: [String] = []
        if let name = project.iconFileName { names.append(name) }
        names += project.apps.compactMap { $0.iconFileName }
        names += project.tweaks.compactMap { $0.iconFileName }
        var seen = Set<String>()
        var out: [(name: String, data: Data)] = []
        for name in names where seen.insert(name).inserted {
            if let data = store.iconData(fileName: name) {
                out.append((name, data))
            }
        }
        return out
    }

    // MARK: - Import

    /// Fetch + parse a source URL into a new project.
    /// Returns (projectID, notes) or throws a plain message.
    func importSource(from urlText: String) async throws -> (String, [String], String) {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TapValidation.isValidHTTPURL(trimmed),
              let url = URL(string: trimmed) else {
            throw TapImportError.message(
                "That is not a valid http/https source URL.")
        }
        let data: Data
        do {
            let (fetched, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw TapImportError.message(
                    "The server answered \(http.statusCode) for that URL, so there is no source to import there.")
            }
            data = fetched
        } catch let error as TapImportError {
            throw error
        } catch {
            throw TapImportError.message(
                "Could not fetch that URL. Check your connection and the link. (\(error.localizedDescription))")
        }
        return try await importSource(data: data, sourceURL: trimmed)
    }

    /// Parse already-fetched source data (URL import or opened
    /// file). Parsing a 200+ app source happens off the main
    /// thread; only adding the project touches state.
    func importSource(data: Data, sourceURL: String) async throws -> (String, [String], String) {
        let result = await Task.detached(priority: .userInitiated) {
            TapImport.parse(data: data, sourceURL: sourceURL)
        }.value
        guard let result else {
            throw TapImportError.message(
                "That document is not a source TapRoom understands (BrewStore, AltStore-family, or an ESign app list). Nothing was imported.")
        }
        let id = addProject(result.project)
        return (id, result.notes, result.formatName)
    }
}

enum TapImportError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
}
