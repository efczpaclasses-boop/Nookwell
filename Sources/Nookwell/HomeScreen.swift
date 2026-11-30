#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import Foundation
import NookwellCore
import Observation
import SwiftUI

/// Home's widgets. Reads a small settings file and, only while Home is on screen, volume numbers,
/// the top level of Downloads, and a bounded recent-files query. It does not walk the disk.
@MainActor
@Observable
final class HomeController {
    private let store: HomeStore?
    private(set) var editor: HomeEditor
    var isEditing = false
    var selectedID: UUID?
    var showGallery = false
    var showReset = false
    var showTidyNote = false
    var storage: [StorageReading] = []
    var downloadCount: Int?
    var recent: [OpenedFile] = []
    var pinnedFacts: [UUID: FolderFacts] = [:]
    var now = Date()
    private var saveTask: Task<Void, Never>?
    private var watch: DispatchSourceFileSystemObject?
    private var watchFD: Int32 = -1
    private var query: NSMetadataQuery?
    private var queryToken: NSObjectProtocol?

    init() {
        if let directory = HomeController.supportDirectory() {
            let store = HomeStore(directory: directory)
            self.store = store
            switch store.load() {
            case .loaded(let board), .missing(let board):
                editor = HomeEditor(board: board)
            case .replacedWithDefault(let board):
                editor = HomeEditor(board: board)
                try? store.save(board)
            }
        } else {
            store = nil
            editor = HomeEditor()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        guard let store else { return }
        try? store.save(editor.board)
    }

    func undo() {
        var copy = editor
        guard copy.undo() else { return }
        editor = copy
        noteChange()
    }

    func redo() {
        var copy = editor
        guard copy.redo() else { return }
        editor = copy
        noteChange()
    }

    func add(_ kind: HomeWidgetKind) {
        guard kind != .pinned else { return }
        _ = change { $0.add(kind) }
    }

    func addPinned() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Pin"
        panel.message = "Choose a folder to pin. Nookwell will not change it."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let name = FileManager.default.displayName(atPath: url.path)
        _ = change { $0.add(.pinned, pinnedPath: url.path, pinnedName: name) }
    }

    func retarget(_ id: UUID) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose another folder. The old one is left where it is."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let name = FileManager.default.displayName(atPath: url.path)
        _ = change { $0.retarget(id, path: url.path, name: name) }
    }

    func remove(_ id: UUID) {
        _ = change { $0.remove(id: id) }
        var facts = pinnedFacts
        facts[id] = nil
        pinnedFacts = facts
    }

    func move(_ id: UUID, direction: Int) {
        _ = change { $0.move(id: id, direction: direction) }
    }

    func moveSelection(direction: Int) {
        guard let id = selectedID else { return }
        move(id, direction: direction)
    }

    func place(_ id: UUID, before target: UUID) {
        _ = change { $0.place(id, before: target) }
    }

    func reset() {
        var copy = editor
        copy.reset()
        editor = copy
        noteChange()
        showReset = false
    }

    func refreshStorage() {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeURLKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey
        ]
        let fm = FileManager.default
        let urls = fm.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
        var readings: [StorageReading] = []
        var seen = Set<String>()
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: keys),
                  let total = values.volumeTotalCapacity, total > 0,
                  let free = values.volumeAvailableCapacityForImportantUsage else { continue }
            let identity = Self.volumePath(of: url)
            guard seen.insert(identity).inserted else { continue }
            readings.append(StorageReading(
                name: values.volumeName ?? url.lastPathComponent,
                path: identity,
                free: free,
                total: Int64(total)
            ))
        }
        let startup = Self.volumePath(of: URL(fileURLWithPath: "/"))
        if let index = readings.firstIndex(where: { $0.path == startup || $0.path == "/" }) {
            let disk = readings.remove(at: index)
            readings.insert(disk, at: 0)
        }
        storage = Array(readings.prefix(3))
    }

    func refreshDownloads() {
        let downloads = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads", isDirectory: true)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isHiddenKey, .addedToDirectoryDateKey, .creationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: downloads, includingPropertiesForKeys: Array(keys), options: []
        ) else {
            downloadCount = 0
            return
        }
        let entries: [DownloadEntry] = urls.map { url in
            let values = try? url.resourceValues(forKeys: keys)
            let name = url.lastPathComponent
            let hidden = (values?.isHidden ?? false) || name.hasPrefix(".")
            return DownloadEntry(
                isDirectory: values?.isDirectory ?? false,
                isHidden: hidden,
                added: values?.addedToDirectoryDate ?? values?.creationDate
            )
        }
        downloadCount = DownloadsTally.looseNewCount(entries, now: Date())
    }

    func startWatchingDownloads() {
        stopWatchingDownloads()
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads", isDirectory: true).path
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return }
        watchFD = fd
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend],
            queue: .global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor in self?.refreshDownloads() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watch = source
    }

    func stopWatchingDownloads() {
        watch?.cancel()
        watch = nil
        watchFD = -1
    }

    func startRecentQuery() {
        stopRecentQuery()
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        let cutoff = Date().addingTimeInterval(-14 * 24 * 60 * 60)
        query.predicate = NSPredicate(format: "kMDItemLastUsedDate >= %@", cutoff as NSDate)
        query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemPathKey, ascending: true)]
        self.query = query
        queryToken = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.finishRecentQuery() }
        }
        query.start()
    }

    func stopRecentQuery() {
        if let queryToken { NotificationCenter.default.removeObserver(queryToken) }
        queryToken = nil
        query?.stop()
        query = nil
    }

    private func finishRecentQuery() {
        guard let query else { return }
        query.disableUpdates()
        var files: [OpenedFile] = []
        for case let item as NSMetadataItem in query.results {
            guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
            let name = (item.value(forAttribute: NSMetadataItemDisplayNameKey) as? String) ?? URL(fileURLWithPath: path).lastPathComponent
            let used = (item.value(forAttribute: "kMDItemLastUsedDate") as? Date) ?? .distantPast
            files.append(OpenedFile(path: path, name: name, lastUsed: used))
            if files.count >= 40 { break }
        }
        recent = RecentFiles.newest(files, limit: 12)
        stopRecentQuery()
    }

    func measurePinned(_ id: UUID, path: String) async {
        let facts = await Task.detached(priority: .utility) {
            FolderMeasure().inspect(URL(fileURLWithPath: path, isDirectory: true)) { Task.isCancelled }
        }.value
        guard !Task.isCancelled else { return }
        var next = pinnedFacts
        next[id] = facts
        pinnedFacts = next
    }

    private func change(_ body: (inout HomeEditor) -> Bool) -> Bool {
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

    /// `URLResourceValues` on this SDK has no `volumeURL` property. The resource key does.
    private static func volumePath(of url: URL) -> String {
        var value: AnyObject?
        try? (url as NSURL).getResourceValue(&value, forKey: .volumeURLKey)
        if let volume = value as? URL { return volume.path }
        return url.path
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

struct StorageReading: Identifiable, Equatable {
    var name: String
    var path: String
    var free: Int64
    var total: Int64
    var id: String { path }
    var used: Double { VolumeMath.usedFraction(free: free, total: total) }
}

struct HomeScreen: View {
    @Environment(\.theme) private var theme
    var session: BrowserSession
    var sidebar: SidebarController
    @Bindable var home: HomeController
    @FocusState private var searchFocused: Bool
    @State private var query = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                searchField
                chips
                widgetHeader
                if home.editor.board.widgets.isEmpty {
                    emptyWidgets
                } else {
                    widgetGrid
                }
                recentSection
            }
            .padding(.top, 48)
            .padding(.bottom, 32)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(theme.color("bg.window"))
        .navigationTitle("Home")
        .onAppear { searchFocused = true }
        .task { await live() }
        .contextMenu {
            Button(home.isEditing ? "Done" : "Edit Widgets") { home.isEditing.toggle() }
        }
        .sheet(isPresented: $home.showGallery) { WidgetGallery(home: home) }
        .sheet(isPresented: $home.showTidyNote) { tidyNote }
        .confirmationDialog("Replace your widgets with the default three?", isPresented: $home.showReset, titleVisibility: .visible) {
            Button("Reset") { home.reset() }
            Button("Cancel", role: .cancel) {}
        }
        .background { widgetEscape }
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.color("text.tertiary"))
            TextField("Search folders, files and words inside…", text: $query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
            Text("⌘K")
                .font(.system(size: 11))
                .foregroundStyle(theme.color("text.tertiary"))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(theme.color("fill.track"), in: Capsule())
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(theme.color("bg.raised"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.color("stroke.hairline")))
        .help("Search comes in a later version")
    }

    private var chips: some View {
        HStack(spacing: 8) {
            chip("calendar", "This week")
            chip("camera.viewfinder", "Screenshots")
            chip("internaldrive", "Over 100 MB")
            chip("doc.richtext", "PDFs")
        }
    }

    private func chip(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 12))
            Text(title).font(.system(size: 11))
        }
        .foregroundStyle(theme.color("text.secondary"))
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(theme.color("fill.track"), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .help("Search comes in a later version")
    }

    private var widgetHeader: some View {
        HStack {
            Text("Widgets")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
            Spacer()
            Button(home.isEditing ? "Done" : "Edit") { home.isEditing.toggle() }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: home.isEditing ? .semibold : .regular))
                .foregroundStyle(theme.color("accent.ink"))
        }
    }

    private var widgetGrid: some View {
        VStack(spacing: 16) {
            ForEach(Array(home.editor.board.rows().enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 16) {
                    ForEach(row) { widget in
                        widgetCard(widget)
                            .frame(width: widget.kind.wide ? 496 : 240, height: 132)
                    }
                    if home.isEditing, row.count < 3, !row.contains(where: \.kind.wide) {
                        addTile.frame(width: 240, height: 132)
                    }
                    Spacer(minLength: 0)
                }
            }
            if home.isEditing, home.editor.board.rows().last?.count == 3 || home.editor.board.rows().last?.contains(where: \.kind.wide) == true {
                HStack {
                    addTile.frame(width: 240, height: 132)
                    Spacer()
                }
            }
        }
    }

    private var emptyWidgets: some View {
        VStack(spacing: 8) {
            Text("No widgets yet")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
            Text("Add storage, downloads, a pinned folder and more.")
                .font(.system(size: 11))
                .foregroundStyle(theme.color("text.secondary"))
            Button("Add widget") { home.showGallery = true }
                .buttonStyle(.borderedProminent)
                .tint(theme.color("accent.fill"))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 132)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.color("stroke.hairline"), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        )
    }

    private var addTile: some View {
        Button { home.showGallery = true } label: {
            VStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 20))
                Text("Add widget").font(.system(size: 13))
            }
            .foregroundStyle(theme.color("text.secondary"))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(theme.color("stroke.hairline"), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            )
        }
        .buttonStyle(.plain)
        .disabled(home.editor.board.isFull)
        .help(home.editor.board.isFull ? HomeBoard.fullReason : "Add a widget")
    }

    private func widgetCard(_ widget: HomeWidget) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(theme.color(strip(widget.kind))).frame(height: 4)
            Text(widget.kind == .pinned ? (widget.pinnedName ?? "Pinned folder") : widget.kind.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.color(ink(widget.kind)))
            body(for: widget)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.color("bg.card"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.color("stroke.hairline")))
        .overlay {
            if home.isEditing {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(theme.color("accent.ink").opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .overlay {
            if home.selectedID == widget.id && home.isEditing {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(theme.color("accent.ink"), lineWidth: 3)
            }
        }
        .overlay(alignment: .topLeading) {
            if home.isEditing {
                Button { home.remove(widget.id) } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.color("text.primary"))
                        .frame(width: 20, height: 20)
                        .background(theme.color("bg.raised"), in: Circle())
                        .overlay(Circle().strokeBorder(theme.color("stroke.hairline")))
                }
                .buttonStyle(.plain)
                .offset(x: -6, y: -6)
            }
        }
        .overlay(alignment: .topTrailing) {
            if home.isEditing {
                Image(systemName: "circle.grid.3x2.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(theme.color("text.tertiary"))
                    .onDrag { NSItemProvider(object: "widget:\(widget.id.uuidString)" as NSString) }
                    .padding(8)
            }
        }
        .onDrop(of: [.plainText], isTargeted: nil) { providers in
            guard let provider = providers.first else { return false }
            provider.loadItem(forTypeIdentifier: "public.utf8-plain-text") { item, _ in
                let text = item as? String ?? (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
                guard let text, text.hasPrefix("widget:"), let id = UUID(uuidString: String(text.dropFirst(7))) else { return }
                Task { @MainActor in home.place(id, before: widget.id) }
            }
            return true
        }
        .onTapGesture { home.selectedID = widget.id }
        .task(id: widget.pinnedPath) {
            guard widget.kind == .pinned, let path = widget.pinnedPath else { return }
            await home.measurePinned(widget.id, path: path)
        }
    }

    @ViewBuilder
    private func body(for widget: HomeWidget) -> some View {
        switch widget.kind {
        case .storage:
            storageBody
        case .downloads:
            downloadsBody
        case .pinned:
            pinnedBody(widget)
        case .recent:
            recentBody(limit: 4)
        case .clock:
            clockBody
        case .workspaces:
            Text("A list of workspaces comes later.")
                .font(.system(size: 13))
                .foregroundStyle(theme.color("text.secondary"))
        }
    }

    private var storageBody: some View {
        HStack(spacing: 12) {
            if let disk = home.storage.first {
                ZStack {
                    Circle().stroke(theme.color("fill.track"), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: disk.used)
                        .stroke(theme.color("accent.fill"), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int((disk.used * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold))
                }
                .frame(width: 44, height: 44)
                .onTapGesture { openFolder(URL(fileURLWithPath: disk.path, isDirectory: true)) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(ByteText.format(disk.free)) free of \(ByteText.format(disk.total))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.color("text.primary"))
                        .lineLimit(2)
                    ForEach(Array(home.storage.dropFirst().prefix(2))) { volume in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(volume.name).font(.system(size: 11)).foregroundStyle(theme.color("text.secondary"))
                            Capsule().fill(theme.color("fill.track")).frame(height: 4)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(theme.color("accent.fill")).frame(width: 80 * volume.used)
                                }
                        }
                        .onTapGesture { openFolder(URL(fileURLWithPath: volume.path, isDirectory: true)) }
                    }
                }
            } else {
                Text("—").font(.system(size: 28, weight: .semibold))
            }
        }
    }

    private var downloadsBody: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(home.downloadCount.map { "\($0) new" } ?? "—")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
                .onTapGesture {
                    openFolder(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true))
                }
            Button("Tidy…") { home.showTidyNote = true }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(theme.color("accent.ink"))
        }
    }

    @ViewBuilder
    private func pinnedBody(_ widget: HomeWidget) -> some View {
        let look = home.editor.board.pinnedLook(id: widget.id) { FileManager.default.fileExists(atPath: $0) }
        switch look {
        case .choose:
            Button("Choose a folder…") { home.retarget(widget.id) }
                .buttonStyle(.plain)
                .foregroundStyle(theme.color("accent.ink"))
        case .ready(let name, let path):
            let facts = home.pinnedFacts[widget.id]
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.color("text.primary"))
                Text(FolderText.folderSummary(count: facts?.itemCount, bytes: facts?.totalBytes, sizeReady: facts?.sizeReady == true))
                    .font(.system(size: 13))
                    .foregroundStyle(theme.color("text.secondary"))
                Button("Change folder…") { home.retarget(widget.id) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color("accent.ink"))
            }
            .onTapGesture { openFolder(URL(fileURLWithPath: path, isDirectory: true)) }
        case .missing(let name, _):
            VStack(alignment: .leading, spacing: 4) {
                Label("Can't find '\(name)'", systemImage: "exclamationmark.triangle")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.color("warning.ink"))
                HStack {
                    Button("Choose another folder…") { home.retarget(widget.id) }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.color("accent.ink"))
                    Button("Remove") { home.remove(widget.id) }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.color("text.secondary"))
                }
                .font(.system(size: 11))
            }
        }
    }

    private func recentBody(limit: Int) -> some View {
        let files = Array(home.recent.prefix(limit))
        return VStack(alignment: .leading, spacing: 2) {
            if files.isEmpty {
                Text("Files you open will show here.")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color("text.secondary"))
            }
            ForEach(files) { file in
                HStack {
                    Text(file.name).lineLimit(1).font(.system(size: 13))
                    Spacer()
                    Text(RecentFiles.relative(file.lastUsed, now: home.now, calendar: .current))
                        .font(.system(size: 11))
                        .foregroundStyle(theme.color("text.secondary"))
                }
                .frame(height: 22)
                .onTapGesture { openRecent(file) }
            }
        }
    }

    private var clockBody: some View {
        let face = ClockFace.describe(date: home.now, calendar: .current, twentyFourHour: uses24Hour)
        return VStack(alignment: .leading, spacing: 2) {
            Text(face.time).font(.system(size: 28, weight: .semibold)).foregroundStyle(theme.color("text.primary"))
            Text("\(face.weekday) \(face.dateLine)").font(.system(size: 13)).foregroundStyle(theme.color("text.primary"))
            Text(face.week).font(.system(size: 11)).foregroundStyle(theme.color("text.secondary"))
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent")
                .font(.system(size: 15, weight: .semibold))
            if home.recent.isEmpty {
                Text("Files you open will show here.")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color("text.secondary"))
            } else {
                let files = Array(home.recent.prefix(12))
                let columns = [GridItem(.adaptive(minimum: 112, maximum: 112), spacing: 16)]
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    ForEach(files) { file in
                        VStack(alignment: .leading, spacing: 4) {
                            RoundedRectangle(cornerRadius: 6).fill(theme.color("kind.document"))
                                .frame(height: 64)
                                .overlay(Image(systemName: "doc").foregroundStyle(theme.color("accent.onFill")))
                            Text(file.name).font(.system(size: 11)).lineLimit(2)
                            Text(RecentFiles.relative(file.lastUsed, now: home.now, calendar: .current))
                                .font(.system(size: 11))
                                .foregroundStyle(theme.color("text.secondary"))
                        }
                        .frame(width: 112)
                        .onTapGesture { openRecent(file) }
                    }
                }
            }
        }
    }

    private var tidyNote: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tidy")
                .font(.system(size: 22, weight: .semibold))
            Text("Tidy isn't in this version yet. Nothing will be moved.")
                .font(.system(size: 13))
                .foregroundStyle(theme.color("text.secondary"))
            HStack {
                Spacer()
                Button("OK") { home.showTidyNote = false }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420)
        .background(theme.color("bg.raised"))
    }

    private var widgetEscape: some View {
        Button("Leave widget edit") {
            home.isEditing = false
        }
        .keyboardShortcut(.cancelAction)
        .disabled(!home.isEditing || home.showGallery || home.showReset || home.showTidyNote)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private var uses24Hour: Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: Locale.current) ?? ""
        return !format.contains("a")
    }

    private func strip(_ kind: HomeWidgetKind) -> String {
        switch kind {
        case .storage: return "kind.installer"
        case .downloads: return "accent.fill"
        case .pinned: return "folder.plain"
        case .recent: return "kind.document"
        case .clock: return "kind.audio"
        case .workspaces: return "kind.pdf"
        }
    }

    private func ink(_ kind: HomeWidgetKind) -> String {
        switch kind {
        case .storage: return "kind.installer.ink"
        case .downloads: return "accent.ink"
        case .pinned: return "folder.plain.ink"
        case .recent: return "kind.document.ink"
        case .clock: return "kind.audio.ink"
        case .workspaces: return "kind.pdf.ink"
        }
    }

    private func openFolder(_ url: URL) {
        sidebar.selectedID = nil
        session.isShowingFolder = true
        session.show(url)
    }

    private func openRecent(_ file: OpenedFile) {
        let url = URL(fileURLWithPath: file.path)
        if NSEvent.modifierFlags.contains(.option) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    private func live() async {
        home.refreshStorage()
        home.refreshDownloads()
        home.startWatchingDownloads()
        home.startRecentQuery()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60))
            if Task.isCancelled { break }
            home.now = Date()
            home.refreshStorage()
        }
        home.stopWatchingDownloads()
        home.stopRecentQuery()
    }
}

private struct WidgetGallery: View {
    @Environment(\.theme) private var theme
    @Bindable var home: HomeController

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add a widget")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
            let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(HomeWidgetKind.allCases, id: \.self) { kind in
                    galleryCard(kind)
                }
            }
            HStack {
                Button("Reset to Defaults…") { home.showReset = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.color("text.secondary"))
                Spacer()
                if home.editor.board.isFull {
                    Text(HomeBoard.fullReason)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.color("text.secondary"))
                }
                Button("Done") { home.showGallery = false }
                    .keyboardShortcut(.defaultAction)
            }
            .font(.system(size: 13))
        }
        .padding(20)
        .frame(width: 600, height: 480)
        .background(theme.color("bg.raised"))
    }

    private func galleryCard(_ kind: HomeWidgetKind) -> some View {
        let added = !home.editor.board.canAdd(kind)
        return HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 8)
                .fill(theme.color("bg.card"))
                .frame(width: 96, height: 72)
                .overlay(Text(kind.wide ? "Wide" : "Small").font(.system(size: 11)).foregroundStyle(theme.color("text.secondary")))
            VStack(alignment: .leading, spacing: 4) {
                Text(kind.title).font(.system(size: 15, weight: .semibold))
                Text(kind.blurb).font(.system(size: 11)).foregroundStyle(theme.color("text.secondary")).lineLimit(2)
                Text(kind.wide ? "Wide" : "Small")
                    .font(.system(size: 11))
                    .padding(.horizontal, 6)
                    .background(theme.color("fill.track"), in: Capsule())
                Button(added ? "Added" : "Add") {
                    if kind == .pinned { home.addPinned() }
                    else { home.add(kind) }
                }
                .disabled(added || home.editor.board.isFull)
                .buttonStyle(.borderedProminent)
                .tint(theme.color("accent.fill"))
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .background(theme.color("bg.card"), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.color("stroke.hairline")))
    }
}
#endif
