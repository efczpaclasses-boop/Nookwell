#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import Foundation
import NookwellCore
import Observation
import UniformTypeIdentifiers

/// Sidebar edits and the small settings file. Shortcuts are paths only: nothing here reads a folder's contents.
@MainActor
@Observable
final class SidebarController {
    private let store: SidebarStore?
    private(set) var editor: SidebarEditor
    var isEditing = false
    var renameID: UUID?
    var renameText = ""
    var selectedID: UUID?
    var loadMessage: String?
    var banner: String?
    var volumes: [SidebarVolume] = []
    var macName = "This Mac"
    var bytesFree: Int64?
    var bytesTotal: Int64?
    var showTemplates = false
    var showResetConfirm = false
    var keepOwnSections = true
    var templateID: SidebarTemplate = .standard
    var pendingUnavailable: UUID?
    private var existsCache: [String: Bool] = [:]
    private var saveTask: Task<Void, Never>?
    private var bannerTask: Task<Void, Never>?

    init() {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let places = PlaceSet.resolve(home: home) { fm.fileExists(atPath: $0) }
        if let directory = Self.supportDirectory() {
            let store = SidebarStore(directory: directory)
            self.store = store
            switch store.load(homePath: home, places: places) {
            case .loaded(let snapshot), .missing(let snapshot):
                editor = SidebarEditor(snapshot: snapshot)
            case .replacedWithDefault(let snapshot, let message):
                editor = SidebarEditor(snapshot: snapshot)
                loadMessage = message
                try? store.save(snapshot)
            }
        } else {
            store = nil
            editor = SidebarEditor(homePath: home, places: places)
            loadMessage = "The sidebar couldn't be saved."
        }
        selectedID = editor.layout.home.id
    }

    var homeURL: URL {
        URL(fileURLWithPath: editor.layout.home.path ?? FileManager.default.homeDirectoryForCurrentUser.path,
            isDirectory: true)
    }

    func exists(_ path: String) -> Bool {
        if let cached = existsCache[path] { return cached }
        let found = FileManager.default.fileExists(atPath: path)
        existsCache[path] = found
        return found
    }

    func refreshFacts() {
        existsCache.removeAll(keepingCapacity: true)
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeIsInternalKey]
        let urls = fm.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
        volumes = urls.map { url in
            let values = try? url.resourceValues(forKeys: keys)
            return SidebarVolume(
                name: values?.volumeName ?? (url.path == "/" ? "This Mac" : url.lastPathComponent),
                path: url.path,
                isInternal: values?.volumeIsInternal ?? true
            )
        }
        if let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey
        ]) {
            bytesFree = values.volumeAvailableCapacityForImportantUsage
            if let total = values.volumeTotalCapacity { bytesTotal = Int64(total) }
        }
        macName = Host.current().localizedName ?? "This Mac"
    }

    func currentPlaces() -> PlaceSet {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return PlaceSet.resolve(home: home) { FileManager.default.fileExists(atPath: $0) }
    }

    func toggleEditing() {
        if isEditing { commitRename() }
        isEditing.toggle()
    }

    func beginRename(id: UUID, text: String) {
        guard isEditing else { return }
        renameID = id
        renameText = text
        selectedID = id
    }

    func commitRename() {
        guard let id = renameID else { return }
        renameID = nil
        if editor.layout.sections.contains(where: { $0.id == id }) {
            _ = change { $0.renameSection(id: id, to: renameText) == .updated }
        } else {
            _ = change { $0.renameShortcut(id: id, to: renameText) == .updated }
        }
    }

    func cancelRename() {
        renameID = nil
    }

    func addSection() {
        guard change({ $0.addSection() }) else { return }
        if let id = editor.layout.sections.last?.id {
            beginRename(id: id, text: editor.layout.sections.last?.name ?? "New Section")
        }
    }

    func addFolder(to sectionID: UUID) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add"
        panel.message = "Choose a folder or file to pin in the sidebar. Nookwell only stores the shortcut."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        addURL(url, to: sectionID)
    }

    func addURL(_ url: URL, to sectionID: UUID) {
        let directory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        let name = FileManager.default.displayName(atPath: url.path)
        _ = change {
            $0.addShortcut(path: url.path, originalName: name,
                           symbolName: directory ? "folder" : "doc", to: sectionID)
        }
        existsCache[url.path] = true
    }

    func locatePending() {
        guard let id = pendingUnavailable else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Locate"
        panel.message = "Choose the folder or file this shortcut should open."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let name = FileManager.default.displayName(atPath: url.path)
        _ = change { $0.retarget(id: id, path: url.path, originalName: name) }
        existsCache[url.path] = true
        pendingUnavailable = nil
    }

    func removePending() {
        guard let id = pendingUnavailable else { return }
        _ = change { $0.removeShortcut(id: id) }
        pendingUnavailable = nil
    }

    func remove(_ id: UUID) {
        if editor.layout.sections.contains(where: { $0.id == id }) {
            _ = change { $0.removeSection(id: id) }
        } else {
            _ = change { $0.removeShortcut(id: id) }
        }
    }

    func hideVolume(path: String, section: UUID) {
        _ = change { $0.hideVolume(path: path, in: section) }
    }

    func moveSelection(direction: Int) {
        guard isEditing, let id = selectedID else { return }
        if editor.layout.sections.contains(where: { $0.id == id }) {
            _ = change { $0.moveSection(id: id, direction: direction) }
        } else {
            _ = change { $0.moveShortcut(id: id, direction: direction) }
        }
    }

    func place(row: UUID, in section: UUID, before: UUID?) {
        _ = change { $0.placeShortcut(row, in: section, before: before) }
    }

    func place(section: UUID, before: UUID?) {
        _ = change { $0.placeSection(section, before: before) }
    }

    func useOriginalName(_ id: UUID) {
        _ = change { $0.useOriginalName(id: id) }
    }

    func applySelectedTemplate() {
        let template = templateID
        let places = currentPlaces()
        let keep = keepOwnSections
        var copy = editor
        let change = copy.apply(template: template, places: places, keepOwn: keep)
        editor = copy
        noteChange()
        showTemplates = false
        showBanner("Sidebar set to \(template.title) · Undo")
        _ = change
    }

    func restorePrevious() {
        var copy = editor
        guard copy.restorePrevious() else { return }
        editor = copy
        noteChange()
        banner = nil
    }

    func resetToDefault() {
        var copy = editor
        copy.reset(homePath: FileManager.default.homeDirectoryForCurrentUser.path, places: currentPlaces())
        editor = copy
        noteChange()
        showResetConfirm = false
        showTemplates = false
    }

    func undo() {
        var copy = editor
        guard copy.undo() else { return }
        editor = copy
        noteChange()
        banner = nil
    }

    func redo() {
        var copy = editor
        guard copy.redo() else { return }
        editor = copy
        noteChange()
    }

    func saveNow() {
        saveTask?.cancel()
        guard let store else { return }
        do {
            try store.save(editor.snapshot)
        } catch {
            loadMessage = "The sidebar couldn't be saved."
        }
    }

    func handleDrop(_ providers: [NSItemProvider], section: UUID, before: UUID?) -> Bool {
        if let file = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) {
            file.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { item, _ in
                let url: URL?
                if let urlItem = item as? URL {
                    url = urlItem
                } else if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else {
                    url = nil
                }
                guard let url else { return }
                Task { @MainActor in
                    let target: UUID?
                    if self.editor.layout.section(id: section)?.kind == .custom {
                        target = section
                    } else {
                        target = self.editor.layout.sections.first { $0.key == "favourites" }?.id
                            ?? self.editor.layout.sections.first { $0.kind == .custom }?.id
                    }
                    if let target { self.addURL(url, to: target) }
                }
            }
            return true
        }
        if let row = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) }) {
            row.loadItem(forTypeIdentifier: UTType.plainText.identifier) { item, _ in
                let text = item as? String ?? (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
                guard let text else { return }
                Task { @MainActor in
                    self.applyDragText(text, section: section, before: before)
                }
            }
            return true
        }
        return false
    }

    private func applyDragText(_ text: String, section: UUID, before: UUID?) {
        if text.hasPrefix("row:"), let id = UUID(uuidString: String(text.dropFirst(4))) {
            place(row: id, in: section, before: before)
        } else if text.hasPrefix("section:"), let id = UUID(uuidString: String(text.dropFirst(8))) {
            place(section: id, before: before ?? section)
        }
    }

    private func change(_ body: (inout SidebarEditor) -> Bool) -> Bool {
        var copy = editor
        guard body(&copy) else { return false }
        editor = copy
        noteChange()
        return true
    }

    private func noteChange() {
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self.saveNow()
        }
    }

    private func showBanner(_ text: String) {
        banner = text
        bannerTask?.cancel()
        bannerTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            if self.banner == text { self.banner = nil }
        }
    }

    private static func supportDirectory() -> URL? {
        let fm = FileManager.default
        guard let base = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                      appropriateFor: nil, create: true) else { return nil }
        let directory = base.appendingPathComponent("Nookwell", isDirectory: true)
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            return directory
        } catch {
            return nil
        }
    }
}
#endif
