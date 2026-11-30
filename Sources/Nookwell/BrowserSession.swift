#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import Foundation
import NookwellCore
import Observation

enum CardSize: Equatable, Sendable {
    case small, medium, large

    var width: CGFloat {
        switch self {
        case .small: return 112
        case .medium: return 148
        case .large: return 196
        }
    }
}

enum BrowsePhase: Equatable {
    case loading
    case ready
    case failed(FolderReadFailure)
}

enum KnownFolders {
    static func home() -> URL {
        FolderURL.normalize(FileManager.default.homeDirectoryForCurrentUser)
    }

    static func downloads() -> URL {
        FolderURL.normalize(home().appendingPathComponent("Downloads", isDirectory: true))
    }
}

private struct LoadedFolder: Sendable {
    var folders: [CatalogItem]
    var files: [CatalogItem]
    var failure: FolderReadFailure?
    var bytesAvailable: Int64?
    var crumbs: [PathCrumb]

    static func load(_ url: URL, rootTitle: String) -> LoadedFolder {
        let result = LocalDirectoryReader().read(at: url)
        let fm = FileManager()
        let crumbs = pathCrumbs(for: url, rootTitle: rootTitle).map { crumb in
            PathCrumb(url: crumb.url, title: fm.displayName(atPath: crumb.url.path))
        }
        switch result {
        case .failure(let failure):
            return LoadedFolder(folders: [], files: [], failure: failure, bytesAvailable: nil, crumbs: crumbs)
        case .listing(let items, let available):
            let catalog = FolderCatalog(items: items)
            return LoadedFolder(
                folders: catalog.folders,
                files: catalog.files,
                failure: nil,
                bytesAvailable: available,
                crumbs: crumbs
            )
        }
    }
}

/// One window's folder, history and card size. Reads folders off the main actor. Never writes.
@MainActor
@Observable
final class BrowserSession {
    private(set) var history: NavigationHistory
    private(set) var folders: [CatalogItem] = []
    private(set) var files: [CatalogItem] = []
    private(set) var crumbs: [PathCrumb]
    private(set) var phase: BrowsePhase = .loading
    private(set) var bytesAvailable: Int64?
    private(set) var folderFacts: [String: FolderFacts] = [:]
    var selection: String?
    var cardSize: CardSize = .medium
    var goToPresented = false
    var tidyPresented = false
    var goToText = ""
    var goToMessage: String?
    var allowHelpPresented = false
    var notice: String?
    var isShowingFolder = true

    private var generation = 0
    private var loadTask: Task<Void, Never>?
    private var factOrder: [String] = []

    init() {
        let home = KnownFolders.home()
        history = NavigationHistory(current: home)
        crumbs = pathCrumbs(for: home, rootTitle: "This Mac")
    }

    var canGoBack: Bool { isShowingFolder && history.canGoBack }
    var canGoForward: Bool { isShowingFolder && history.canGoForward }
    var canGoUp: Bool { isShowingFolder && history.canGoUp }
    var currentURL: URL { history.current }

    var currentTitle: String {
        if let last = crumbs.last, last.url.path == history.current.path {
            return last.title
        }
        if history.current.path == "/" {
            return crumbs.first?.title ?? "This Mac"
        }
        return history.current.lastPathComponent
    }

    var statusText: String {
        switch phase {
        case .loading:
            return "Opening…"
        case .failed:
            return "Can't show this folder"
        case .ready:
            return FolderText.status(itemCount: folders.count + files.count, bytesAvailable: bytesAvailable)
        }
    }

    func show(_ url: URL) {
        guard isShowingFolder else { return }
        var next = history
        next.open(url)
        history = next
        reload()
    }

    func goBack() {
        guard isShowingFolder else { return }
        var next = history
        guard next.goBack() else { return }
        history = next
        reload()
    }

    func goForward() {
        guard isShowingFolder else { return }
        var next = history
        guard next.goForward() else { return }
        history = next
        reload()
    }

    func goUp() {
        guard isShowingFolder else { return }
        var next = history
        guard next.goUp() else { return }
        history = next
        reload()
    }

    func open(_ item: CatalogItem) {
        selection = item.id
        let url = history.current.appendingPathComponent(item.name, isDirectory: item.isFolder)
        if item.isFolder {
            show(url)
        } else if !NSWorkspace.shared.open(url) {
            notice = "Nookwell can't open this file."
        }
    }

    func openSelection() {
        guard let selection, let item = (folders + files).first(where: { $0.id == selection }) else { return }
        open(item)
    }

    func reveal(_ item: CatalogItem) {
        let url = history.current.appendingPathComponent(item.name, isDirectory: item.isFolder)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func submitGoTo() {
        guard let url = FolderPath.resolve(goToText, current: history.current, home: KnownFolders.home()) else {
            goToMessage = "Type a path, or the name of a folder here."
            return
        }
        guard FolderProbe.isFolder(url) else {
            goToMessage = "That folder can't be opened."
            return
        }
        goToText = ""
        goToMessage = nil
        goToPresented = false
        show(url)
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Open"
        panel.message = "Choose a folder to show. Nookwell only reads it."
        panel.directoryURL = history.current
        guard panel.runModal() == .OK, let url = panel.url else { return }
        allowHelpPresented = false
        show(url)
    }

    func shrinkCards() {
        switch cardSize {
        case .large: cardSize = .medium
        case .medium: cardSize = .small
        case .small: break
        }
    }

    func growCards() {
        switch cardSize {
        case .small: cardSize = .medium
        case .medium: cardSize = .large
        case .large: break
        }
    }

    func facts(for url: URL) -> FolderFacts? {
        folderFacts[FolderURL.normalize(url).path]
    }

    func remember(_ facts: FolderFacts, for url: URL) {
        let key = FolderURL.normalize(url).path
        var next = folderFacts
        next[key] = facts
        var order = factOrder
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > 48 {
            next.removeValue(forKey: order.removeFirst())
        }
        factOrder = order
        folderFacts = next
    }

    private func reload() {
        loadTask?.cancel()
        generation += 1
        let token = generation
        let url = history.current
        let rootTitle = crumbs.first?.title ?? "This Mac"
        phase = .loading
        folders = []
        files = []
        selection = nil
        bytesAvailable = nil
        notice = nil
        crumbs = pathCrumbs(for: url, rootTitle: rootTitle)
        loadTask = Task { @MainActor in
            let loaded = await Task.detached(priority: .userInitiated) {
                LoadedFolder.load(url, rootTitle: rootTitle)
            }.value
            guard !Task.isCancelled, token == self.generation else { return }
            self.apply(loaded)
        }
    }

    private func apply(_ loaded: LoadedFolder) {
        crumbs = loaded.crumbs
        bytesAvailable = loaded.bytesAvailable
        if let failure = loaded.failure {
            phase = .failed(failure)
            folders = []
            files = []
        } else {
            folders = loaded.folders
            files = loaded.files
            phase = .ready
        }
    }
}

final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var cancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func cancel() {
        lock.lock()
        value = true
        lock.unlock()
    }
}
#endif
