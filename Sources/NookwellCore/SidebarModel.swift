import Foundation

/// A folder the starter templates know about. A missing one is skipped; nothing is created.
public enum WellKnownFolder: String, Codable, CaseIterable, Sendable {
    case desktop, documents, downloads, applications, pictures, movies, music
    case iCloudDrive, developer, projects, code

    public var displayName: String {
        switch self {
        case .desktop: return "Desktop"
        case .documents: return "Documents"
        case .downloads: return "Downloads"
        case .applications: return "Applications"
        case .pictures: return "Pictures"
        case .movies: return "Movies"
        case .music: return "Music"
        case .iCloudDrive: return "iCloud Drive"
        case .developer: return "Developer"
        case .projects: return "Projects"
        case .code: return "Code"
        }
    }

    public var symbolName: String {
        switch self {
        case .desktop: return "desktopcomputer"
        case .documents: return "doc"
        case .downloads: return "arrow.down.circle"
        case .applications: return "square.grid.3x3"
        case .pictures: return "photo"
        case .movies: return "film"
        case .music: return "music.note"
        case .iCloudDrive: return "icloud"
        case .developer, .projects, .code: return "folder"
        }
    }

    public func path(home: String) -> String {
        let root = URL(fileURLWithPath: home, isDirectory: true)
        switch self {
        case .applications:
            return "/Applications"
        case .iCloudDrive:
            return root
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Mobile Documents", isDirectory: true)
                .appendingPathComponent("com~apple~CloudDocs", isDirectory: true)
                .path
        case .desktop: return root.appendingPathComponent("Desktop", isDirectory: true).path
        case .documents: return root.appendingPathComponent("Documents", isDirectory: true).path
        case .downloads: return root.appendingPathComponent("Downloads", isDirectory: true).path
        case .pictures: return root.appendingPathComponent("Pictures", isDirectory: true).path
        case .movies: return root.appendingPathComponent("Movies", isDirectory: true).path
        case .music: return root.appendingPathComponent("Music", isDirectory: true).path
        case .developer: return root.appendingPathComponent("Developer", isDirectory: true).path
        case .projects: return root.appendingPathComponent("Projects", isDirectory: true).path
        case .code: return root.appendingPathComponent("Code", isDirectory: true).path
        }
    }
}

/// Which of those folders are on this Mac. Built from an exists check; it never creates one.
public struct PlaceSet: Equatable, Sendable {
    public var paths: [WellKnownFolder: String]

    public init(paths: [WellKnownFolder: String]) {
        self.paths = paths
    }

    public static func resolve(home: String, exists: (String) -> Bool) -> PlaceSet {
        var paths: [WellKnownFolder: String] = [:]
        for folder in WellKnownFolder.allCases {
            let path = folder.path(home: home)
            if exists(path) { paths[folder] = path }
        }
        return PlaceSet(paths: paths)
    }

    public func path(_ folder: WellKnownFolder) -> String? { paths[folder] }
}

public enum SidebarRowRole: String, Codable, Sendable {
    case home
    case page
    case shortcut
}

public struct SidebarShortcut: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var role: SidebarRowRole
    public var path: String?
    public var originalName: String
    public var customLabel: String?
    public var symbolName: String
    public var colourToken: String?

    public init(id: UUID = UUID(), role: SidebarRowRole, path: String?, originalName: String,
                customLabel: String? = nil, symbolName: String, colourToken: String? = nil) {
        self.id = id
        self.role = role
        self.path = path
        self.originalName = originalName
        self.customLabel = customLabel
        self.symbolName = symbolName
        self.colourToken = colourToken
    }

    public var label: String {
        let custom = customLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return custom.isEmpty ? originalName : custom
    }

    /// The real path, so a renamed row still tells the truth.
    public var tooltip: String { path ?? originalName }

    public func isUnavailable(exists: (String) -> Bool) -> Bool {
        guard role == .shortcut, let path else { return false }
        return !exists(path)
    }
}

public enum SidebarSectionKind: String, Codable, Sendable {
    case custom
    case locations
    case layouts
    case tags
    case smart
}

public struct SidebarSection: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var key: String
    public var kind: SidebarSectionKind
    public var name: String
    public var items: [SidebarShortcut]
    /// A section the user added with New Section. Templates can keep these.
    public var userOwned: Bool
    /// Volume paths the user hid inside Locations.
    public var hiddenPaths: [String]
    public var note: String?

    public init(id: UUID = UUID(), key: String, kind: SidebarSectionKind, name: String,
                items: [SidebarShortcut] = [], userOwned: Bool = false, hiddenPaths: [String] = [],
                note: String? = nil) {
        self.id = id
        self.key = key
        self.kind = kind
        self.name = name
        self.items = items
        self.userOwned = userOwned
        self.hiddenPaths = hiddenPaths
        self.note = note
    }

    public func visibleVolumes(_ volumes: [SidebarVolume]) -> [SidebarVolume] {
        let hidden = Set(hiddenPaths)
        return volumes.filter { !hidden.contains($0.path) }
    }
}

public struct SidebarVolume: Equatable, Sendable, Identifiable {
    public var name: String
    public var path: String
    public var isInternal: Bool
    public var id: String { path }

    public init(name: String, path: String, isInternal: Bool) {
        self.name = name
        self.path = path
        self.isInternal = isInternal
    }
}

public struct SidebarLayout: Codable, Equatable, Sendable {
    public static let maxSections = 12
    public static let maxItems = 50
    public static let sectionLimitReason = "The sidebar already has 12 sections."
    public static let itemLimitReason = "This section already has 50 items."

    public var home: SidebarShortcut
    public var page: SidebarShortcut
    public var sections: [SidebarSection]

    public init(home: SidebarShortcut, page: SidebarShortcut, sections: [SidebarSection]) {
        self.home = home
        self.page = page
        self.sections = sections
    }

    public static func standard(homePath: String, places: PlaceSet) -> SidebarLayout {
        let home = SidebarShortcut(role: .home, path: homePath, originalName: "Home", symbolName: "house")
        let page = SidebarShortcut(role: .page, path: nil, originalName: "Everyday",
                                    symbolName: "square.fill", colourToken: "accent.fill")
        let favourites = shortcuts(places, [.desktop, .documents, .downloads, .applications])
        return SidebarLayout(home: home, page: page, sections: [
            SidebarSection(key: "favourites", kind: .custom, name: "Favourites", items: favourites),
            SidebarSection(key: "locations", kind: .locations, name: "Locations"),
            SidebarSection(key: "layouts", kind: .layouts, name: "Layouts",
                           note: "Saved layouts come later."),
            SidebarSection(key: "tags", kind: .tags, name: "Tags",
                           note: "Tags come later.")
        ])
    }

    public var canAddSection: Bool { sections.count < Self.maxSections }

    public func canAddItem(to sectionID: UUID) -> Bool {
        guard let section = sections.first(where: { $0.id == sectionID }), section.kind == .custom else {
            return false
        }
        return section.items.count < Self.maxItems
    }

    public func section(id: UUID) -> SidebarSection? {
        sections.first { $0.id == id }
    }

    /// Puts Home and the page back if a saved file lost them. Does not create folders.
    public func repaired(homePath: String) -> SidebarLayout {
        var copy = self
        copy.home.role = .home
        copy.home.path = homePath
        if copy.home.originalName.isEmpty { copy.home.originalName = "Home" }
        if copy.home.symbolName.isEmpty { copy.home.symbolName = "house" }
        copy.page.role = .page
        copy.page.path = nil
        if copy.page.originalName.isEmpty { copy.page.originalName = "Everyday" }
        if copy.page.symbolName.isEmpty { copy.page.symbolName = "square.fill" }
        if copy.page.colourToken == nil { copy.page.colourToken = "accent.fill" }
        return copy
    }

    @discardableResult
    public mutating func addSection(name: String = "New Section") -> Bool {
        guard canAddSection else { return false }
        let id = UUID()
        sections.append(SidebarSection(id: id, key: "user:\(id.uuidString)", kind: .custom,
                                        name: name, userOwned: true))
        return true
    }

    @discardableResult
    public mutating func addShortcut(path: String, originalName: String, symbolName: String,
                                     to sectionID: UUID) -> Bool {
        guard let index = sections.firstIndex(where: { $0.id == sectionID }) else { return false }
        guard sections[index].kind == .custom, sections[index].items.count < Self.maxItems else { return false }
        sections[index].items.append(SidebarShortcut(
            role: .shortcut, path: path, originalName: originalName, symbolName: symbolName))
        return true
    }

    @discardableResult
    public mutating func removeSection(id: UUID) -> Bool {
        guard let index = sections.firstIndex(where: { $0.id == id }) else { return false }
        sections.remove(at: index)
        return true
    }

    @discardableResult
    public mutating func removeShortcut(id: UUID) -> Bool {
        for index in sections.indices {
            if let item = sections[index].items.firstIndex(where: { $0.id == id }) {
                sections[index].items.remove(at: item)
                return true
            }
        }
        return false
    }

    @discardableResult
    public mutating func placeSection(_ id: UUID, before target: UUID?) -> Bool {
        guard let from = sections.firstIndex(where: { $0.id == id }) else { return false }
        let section = sections.remove(at: from)
        let index: Int
        if let target, let at = sections.firstIndex(where: { $0.id == target }) {
            index = at
        } else {
            index = sections.count
        }
        guard index != from else {
            sections.insert(section, at: from)
            return false
        }
        sections.insert(section, at: index)
        return true
    }

    public mutating func moveSection(id: UUID, direction: Int) -> Bool {
        guard direction != 0, let index = sections.firstIndex(where: { $0.id == id }) else { return false }
        let target = index + (direction < 0 ? -1 : 1)
        guard sections.indices.contains(target) else { return false }
        sections.swapAt(index, target)
        return true
    }

    /// Moves a shortcut up or down. It can cross into the next custom section, never into an automatic one.
    @discardableResult
    public mutating func moveShortcut(id: UUID, direction: Int) -> Bool {
        guard direction != 0, let place = find(id) else { return false }
        guard sections[place.section].kind == .custom else { return false }
        let next = place.item + (direction < 0 ? -1 : 1)
        if sections[place.section].items.indices.contains(next) {
            sections[place.section].items.swapAt(place.item, next)
            return true
        }
        let neighbour = place.section + (direction < 0 ? -1 : 1)
        guard sections.indices.contains(neighbour), sections[neighbour].kind == .custom else { return false }
        guard sections[neighbour].items.count < Self.maxItems else { return false }
        let item = sections[place.section].items.remove(at: place.item)
        if direction < 0 {
            sections[neighbour].items.append(item)
        } else {
            sections[neighbour].items.insert(item, at: 0)
        }
        return true
    }

    /// Drops a shortcut into a custom section. Automatic sections refuse the drop.
    @discardableResult
    public mutating func placeShortcut(_ id: UUID, in sectionID: UUID, before target: UUID?) -> Bool {
        guard let from = find(id), sections[from.section].kind == .custom else { return false }
        guard sections.contains(where: { $0.id == sectionID && $0.kind == .custom }) else { return false }
        let item = sections[from.section].items.remove(at: from.item)
        guard let dest = sections.firstIndex(where: { $0.id == sectionID }) else { return false }
        if dest != from.section && sections[dest].items.count >= Self.maxItems {
            sections[from.section].items.insert(item, at: min(from.item, sections[from.section].items.count))
            return false
        }
        let index: Int
        if let target, let at = sections[dest].items.firstIndex(where: { $0.id == target }) {
            index = at
        } else {
            index = sections[dest].items.count
        }
        sections[dest].items.insert(item, at: index)
        return true
    }

    @discardableResult
    public mutating func renameSection(id: UUID, to raw: String) -> RenameOutcome {
        guard let index = sections.firstIndex(where: { $0.id == id }) else { return .rejected }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .reverted }
        guard trimmed.count <= 40 else { return .rejected }
        guard trimmed != sections[index].name else { return .reverted }
        sections[index].name = trimmed
        return .updated
    }

    /// Changes the label Nookwell shows. The path and the name on disk stay as they were.
    @discardableResult
    public mutating func renameLabel(id: UUID, to raw: String) -> RenameOutcome {
        if home.id == id {
            var row = home
            let outcome = Self.assignLabel(&row, raw)
            home = row
            return outcome
        }
        if page.id == id {
            var row = page
            let outcome = Self.assignLabel(&row, raw)
            page = row
            return outcome
        }
        guard let place = find(id) else { return .rejected }
        var row = sections[place.section].items[place.item]
        let outcome = Self.assignLabel(&row, raw)
        sections[place.section].items[place.item] = row
        return outcome
    }

    private static func assignLabel(_ row: inout SidebarShortcut, _ raw: String) -> RenameOutcome {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            // Keep the label that was already showing. Use Original Name is what clears it.
            return .reverted
        }
        guard trimmed.count <= 40 else { return .rejected }
        guard trimmed != row.label else { return .reverted }
        row.customLabel = trimmed
        return .updated
    }

    @discardableResult
    public mutating func useOriginalName(id: UUID) -> Bool {
        if home.id == id {
            guard home.customLabel != nil else { return false }
            home.customLabel = nil
            return true
        }
        if page.id == id {
            guard page.customLabel != nil else { return false }
            page.customLabel = nil
            return true
        }
        guard let place = find(id) else { return false }
        guard sections[place.section].items[place.item].customLabel != nil else { return false }
        sections[place.section].items[place.item].customLabel = nil
        return true
    }

    public mutating func retargetShortcut(id: UUID, path: String, originalName: String) -> Bool {
        guard let place = find(id) else { return false }
        sections[place.section].items[place.item].path = path
        sections[place.section].items[place.item].originalName = originalName
        return true
    }

    @discardableResult
    public mutating func hideVolume(path: String, in sectionID: UUID) -> Bool {
        guard let index = sections.firstIndex(where: { $0.id == sectionID }),
              sections[index].kind == .locations else { return false }
        guard !sections[index].hiddenPaths.contains(path) else { return false }
        sections[index].hiddenPaths.append(path)
        return true
    }

    func find(_ id: UUID) -> (section: Int, item: Int)? {
        for section in sections.indices {
            if let item = sections[section].items.firstIndex(where: { $0.id == id }) {
                return (section, item)
            }
        }
        return nil
    }

    static func shortcuts(_ places: PlaceSet, _ folders: [WellKnownFolder]) -> [SidebarShortcut] {
        folders.compactMap { folder in
            guard let path = places.path(folder) else { return nil }
            return SidebarShortcut(role: .shortcut, path: path, originalName: folder.displayName,
                                    symbolName: folder.symbolName)
        }
    }
}

public enum RenameOutcome: Equatable, Sendable {
    case updated
    case reverted
    case rejected
}

public struct TemplateChange: Equatable, Sendable {
    public var added: [String]
    public var removed: [String]
    public var kept: [String]
    public var skipped: [String]

    public var summary: String {
        var parts: [String] = []
        parts.append(contentsOf: added.map { "+ \($0)" })
        parts.append(contentsOf: removed.map { "− \($0)" })
        if !kept.isEmpty { parts.append("Kept: " + kept.joined(separator: ", ")) }
        if !skipped.isEmpty { parts.append("Skipped: " + skipped.joined(separator: ", ")) }
        return parts.isEmpty ? "No change" : parts.joined(separator: " · ")
    }
}

public enum SidebarTemplate: String, CaseIterable, Codable, Sendable {
    case standard = "default"
    case student, creator, developer, minimal

    public var title: String {
        switch self {
        case .standard: return "Default"
        case .student: return "Student"
        case .creator: return "Creator"
        case .developer: return "Developer"
        case .minimal: return "Minimal"
        }
    }

    public var summary: String {
        switch self {
        case .standard: return "Home, favourites and the places on this Mac."
        case .student: return "Today, coursework and media."
        case .creator: return "An inbox, a library and projects."
        case .developer: return "Code folders, downloads and documents."
        case .minimal: return "Favourites and locations, and little else."
        }
    }

    public var symbolName: String {
        switch self {
        case .standard: return "house"
        case .student: return "graduationcap"
        case .creator: return "paintbrush"
        case .developer: return "chevron.left.forwardslash.chevron.right"
        case .minimal: return "square.grid.2x2"
        }
    }

    public var colourToken: String {
        switch self {
        case .standard: return "folder.tint.jade"
        case .student: return "folder.tint.lapis"
        case .creator: return "folder.tint.ruby"
        case .developer: return "kind.code"
        case .minimal: return "folder.tint.topaz"
        }
    }

    /// Folders this template would add when they exist.
    public var wantedFolders: [WellKnownFolder] {
        switch self {
        case .standard: return [.desktop, .documents, .downloads, .applications]
        case .student: return [.desktop, .downloads, .documents, .iCloudDrive, .pictures]
        case .creator: return [.downloads, .desktop, .pictures, .movies, .music, .documents]
        case .developer: return [.developer, .projects, .code, .downloads, .documents]
        case .minimal: return [.downloads, .documents]
        }
    }
}

extension SidebarLayout {
    public func applying(_ template: SidebarTemplate, places: PlaceSet, keepOwn: Bool) -> (layout: SidebarLayout, change: TemplateChange) {
        let built = templateSections(template, places: places)
        var proposed = built
        let owned = sections.filter(\.userOwned)
        if keepOwn {
            for section in owned where proposed.count < Self.maxSections {
                proposed.append(section)
            }
        }
        let currentKeys = Set(sections.map(\.key))
        let proposedKeys = Set(proposed.map(\.key))
        let added = proposed.filter { !currentKeys.contains($0.key) }.map { section in
            if section.kind == .custom {
                let count = section.items.count
                let word = count == 1 ? "folder" : "folders"
                return "\(section.name) (\(count) \(word))"
            }
            return section.name
        }
        let removed = sections.filter { !proposedKeys.contains($0.key) && !(keepOwn && $0.userOwned) }.map(\.name)
        let kept = proposed.filter { $0.userOwned && currentKeys.contains($0.key) }.map(\.name)
        let skipped = template.wantedFolders.filter { places.path($0) == nil }.map {
            "\($0.displayName) isn't on this Mac"
        }
        var layout = self
        layout.sections = proposed
        return (layout, TemplateChange(added: added, removed: removed, kept: kept, skipped: skipped))
    }

    /// Rows for the After column. Removed sections and shortcuts are included so they can be struck through.
    public func afterRows(comparedWith current: SidebarLayout) -> [TemplatePreviewRow] {
        var rows: [TemplatePreviewRow] = [
            TemplatePreviewRow(title: home.label, struck: false, added: false, indent: false),
            TemplatePreviewRow(title: page.label, struck: false, added: false, indent: false)
        ]
        let currentKeys = Set(current.sections.map(\.key))
        let proposedKeys = Set(sections.map(\.key))
        for section in sections {
            let added = !currentKeys.contains(section.key)
            rows.append(TemplatePreviewRow(title: section.name, struck: false, added: added, indent: false))
            let oldItems = current.sections.first { $0.key == section.key }?.items ?? []
            let newPaths = Set(section.items.compactMap(\.path))
            for item in section.items {
                rows.append(TemplatePreviewRow(title: item.label, struck: false, added: added, indent: true))
            }
            for item in oldItems where item.path == nil || !newPaths.contains(item.path ?? "") {
                rows.append(TemplatePreviewRow(title: item.label, struck: true, added: false, indent: true))
            }
        }
        for section in current.sections where !proposedKeys.contains(section.key) {
            rows.append(TemplatePreviewRow(title: section.name, struck: true, added: false, indent: false))
            for item in section.items {
                rows.append(TemplatePreviewRow(title: item.label, struck: true, added: false, indent: true))
            }
        }
        return rows
    }
}

public struct TemplatePreviewRow: Equatable, Sendable {
    public var title: String
    public var struck: Bool
    public var added: Bool
    public var indent: Bool

    public init(title: String, struck: Bool, added: Bool, indent: Bool) {
        self.title = title
        self.struck = struck
        self.added = added
        self.indent = indent
    }
}

extension SidebarLayout {
    private func templateSections(_ template: SidebarTemplate, places: PlaceSet) -> [SidebarSection] {
        switch template {
        case .standard:
            return SidebarLayout.standard(homePath: home.path ?? "/", places: places).sections
        case .student:
            return [
                SidebarSection(key: "today", kind: .custom, name: "Today",
                               items: SidebarLayout.shortcuts(places, [.desktop, .downloads])),
                SidebarSection(key: "coursework", kind: .custom, name: "Coursework",
                               items: SidebarLayout.shortcuts(places, [.documents, .iCloudDrive])),
                SidebarSection(key: "media", kind: .custom, name: "Media",
                               items: SidebarLayout.shortcuts(places, [.pictures])),
                SidebarSection(key: "smart:week-pdfs", kind: .smart, name: "This week's PDFs",
                               note: "PDFs from the last 7 days. This list fills in later."),
                SidebarSection(key: "locations", kind: .locations, name: "Locations")
            ]
        case .creator:
            return [
                SidebarSection(key: "inbox", kind: .custom, name: "Inbox",
                               items: SidebarLayout.shortcuts(places, [.downloads, .desktop])),
                SidebarSection(key: "library", kind: .custom, name: "Library",
                               items: SidebarLayout.shortcuts(places, [.pictures, .movies, .music])),
                SidebarSection(key: "projects", kind: .custom, name: "Projects",
                               items: SidebarLayout.shortcuts(places, [.documents])),
                SidebarSection(key: "smart:footage", kind: .smart, name: "New footage",
                               note: "New videos. This list fills in later."),
                SidebarSection(key: "tags", kind: .tags, name: "Tags", note: "Tags come later."),
                SidebarSection(key: "layouts", kind: .layouts, name: "Layouts",
                               note: "Saved layouts come later."),
                SidebarSection(key: "locations", kind: .locations, name: "Locations")
            ]
        case .developer:
            return [
                SidebarSection(key: "code", kind: .custom, name: "Code",
                               items: SidebarLayout.shortcuts(places, [.developer, .projects, .code])),
                SidebarSection(key: "inbox", kind: .custom, name: "Inbox",
                               items: SidebarLayout.shortcuts(places, [.downloads])),
                SidebarSection(key: "documents", kind: .custom, name: "Documents",
                               items: SidebarLayout.shortcuts(places, [.documents])),
                SidebarSection(key: "smart:installers", kind: .smart, name: "Disk images & installers",
                               note: "Installers in Downloads. This list fills in later."),
                SidebarSection(key: "layouts", kind: .layouts, name: "Layouts",
                               note: "Saved layouts come later."),
                SidebarSection(key: "locations", kind: .locations, name: "Locations")
            ]
        case .minimal:
            return [
                SidebarSection(key: "favourites", kind: .custom, name: "Favourites",
                               items: SidebarLayout.shortcuts(places, [.downloads, .documents])),
                SidebarSection(key: "locations", kind: .locations, name: "Locations")
            ]
        }
    }
}

public struct SidebarSnapshot: Codable, Equatable, Sendable {
    public var layout: SidebarLayout
    public var previousLayout: SidebarLayout?
    public var appliedTemplateName: String?

    public init(layout: SidebarLayout, previousLayout: SidebarLayout? = nil, appliedTemplateName: String? = nil) {
        self.layout = layout
        self.previousLayout = previousLayout
        self.appliedTemplateName = appliedTemplateName
    }
}

/// Edits, undo and template apply. The undo stack is memory only and capped at 40 snapshots.
public struct SidebarEditor: Equatable, Sendable {
    public private(set) var snapshot: SidebarSnapshot
    public private(set) var undoStack: [SidebarSnapshot] = []
    public private(set) var redoStack: [SidebarSnapshot] = []
    public static let undoLimit = 40

    public init(snapshot: SidebarSnapshot) {
        self.snapshot = snapshot
    }

    public init(homePath: String, places: PlaceSet) {
        self.snapshot = SidebarSnapshot(layout: .standard(homePath: homePath, places: places))
    }

    public var layout: SidebarLayout { snapshot.layout }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var canRestorePrevious: Bool { snapshot.previousLayout != nil }

    @discardableResult
    public mutating func commit(_ body: (inout SidebarSnapshot) -> Bool) -> Bool {
        var copy = snapshot
        guard body(&copy), copy != snapshot else { return false }
        undoStack.append(snapshot)
        if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
        redoStack.removeAll()
        snapshot = copy
        return true
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(snapshot)
        snapshot = previous
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(snapshot)
        snapshot = next
        return true
    }

    @discardableResult
    public mutating func addSection() -> Bool {
        commit { $0.layout.addSection() }
    }

    @discardableResult
    public mutating func addShortcut(path: String, originalName: String, symbolName: String, to sectionID: UUID) -> Bool {
        commit { $0.layout.addShortcut(path: path, originalName: originalName, symbolName: symbolName, to: sectionID) }
    }

    @discardableResult
    public mutating func removeSection(id: UUID) -> Bool {
        commit { $0.layout.removeSection(id: id) }
    }

    @discardableResult
    public mutating func removeShortcut(id: UUID) -> Bool {
        commit { $0.layout.removeShortcut(id: id) }
    }

    @discardableResult
    public mutating func moveSection(id: UUID, direction: Int) -> Bool {
        commit { $0.layout.moveSection(id: id, direction: direction) }
    }

    @discardableResult
    public mutating func placeSection(_ id: UUID, before target: UUID?) -> Bool {
        commit { $0.layout.placeSection(id, before: target) }
    }

    @discardableResult
    public mutating func moveShortcut(id: UUID, direction: Int) -> Bool {
        commit { $0.layout.moveShortcut(id: id, direction: direction) }
    }

    @discardableResult
    public mutating func placeShortcut(_ id: UUID, in sectionID: UUID, before target: UUID?) -> Bool {
        commit { $0.layout.placeShortcut(id, in: sectionID, before: target) }
    }

    @discardableResult
    public mutating func renameSection(id: UUID, to name: String) -> RenameOutcome {
        var outcome: RenameOutcome = .rejected
        let changed = commit { snap in
            outcome = snap.layout.renameSection(id: id, to: name)
            return outcome == .updated
        }
        return changed ? .updated : outcome
    }

    @discardableResult
    public mutating func renameShortcut(id: UUID, to name: String) -> RenameOutcome {
        var outcome: RenameOutcome = .rejected
        let changed = commit { snap in
            outcome = snap.layout.renameLabel(id: id, to: name)
            return outcome == .updated
        }
        return changed ? .updated : outcome
    }

    @discardableResult
    public mutating func useOriginalName(id: UUID) -> Bool {
        commit { $0.layout.useOriginalName(id: id) }
    }

    @discardableResult
    public mutating func retarget(id: UUID, path: String, originalName: String) -> Bool {
        commit { $0.layout.retargetShortcut(id: id, path: path, originalName: originalName) }
    }

    @discardableResult
    public mutating func hideVolume(path: String, in sectionID: UUID) -> Bool {
        commit { $0.layout.hideVolume(path: path, in: sectionID) }
    }

    @discardableResult
    public mutating func apply(template: SidebarTemplate, places: PlaceSet, keepOwn: Bool) -> TemplateChange {
        let outcome = layout.applying(template, places: places, keepOwn: keepOwn)
        commit { snap in
            snap.previousLayout = snap.layout
            snap.appliedTemplateName = template.title
            snap.layout = outcome.layout
            return true
        }
        return outcome.change
    }

    @discardableResult
    public mutating func restorePrevious() -> Bool {
        guard snapshot.previousLayout != nil else { return false }
        return commit { snap in
            guard let previous = snap.previousLayout else { return false }
            snap.layout = previous
            return true
        }
    }

    public mutating func reset(homePath: String, places: PlaceSet) {
        commit { snap in
            snap.layout = .standard(homePath: homePath, places: places)
            snap.previousLayout = nil
            snap.appliedTemplateName = nil
            return true
        }
    }
}

public enum SidebarLoad: Equatable, Sendable {
    case loaded(SidebarSnapshot)
    case missing(SidebarSnapshot)
    case replacedWithDefault(SidebarSnapshot, message: String)

    public static let unreadableMessage = "Your sidebar couldn't be loaded, so the default is back."
}

public enum SidebarStoreError: Error, Equatable {
    case outsideStore
}

/// Reads and writes sidebar.json inside one directory Nookwell owns. It never touches a path outside that directory.
public struct SidebarStore: Sendable {
    public let directory: URL
    public static let fileName = "sidebar.json"
    public static let formatVersion = 1

    public init(directory: URL) {
        self.directory = directory
    }

    public var fileURL: URL {
        directory.appendingPathComponent(Self.fileName)
    }

    public func load(homePath: String, places: PlaceSet) -> SidebarLoad {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else {
            return .missing(SidebarSnapshot(layout: .standard(homePath: homePath, places: places)))
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode(StoredSidebar.self, from: data)
            guard decoded.version == Self.formatVersion else { throw StoreFormatError() }
            let snapshot = SidebarSnapshot(
                layout: decoded.layout.repaired(homePath: homePath),
                previousLayout: decoded.previousLayout?.repaired(homePath: homePath),
                appliedTemplateName: decoded.appliedTemplateName
            )
            return .loaded(snapshot)
        } catch {
            archiveUnreadable()
            let fresh = SidebarSnapshot(layout: .standard(homePath: homePath, places: places))
            return .replacedWithDefault(fresh, message: SidebarLoad.unreadableMessage)
        }
    }

    public func save(_ snapshot: SidebarSnapshot) throws {
        let stored = StoredSidebar(
            version: Self.formatVersion,
            layout: snapshot.layout,
            previousLayout: snapshot.previousLayout,
            appliedTemplateName: snapshot.appliedTemplateName
        )
        let data = try JSONEncoder.pretty.encode(stored)
        try write(data, to: fileURL)
    }

    private func archiveUnreadable() {
        guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else { return }
        let backup = directory.appendingPathComponent("sidebar-unreadable-\(UUID().uuidString).json")
        try? write(data, to: backup)
    }

    private func write(_ data: Data, to url: URL) throws {
        try ensureInside(url)
        try data.write(to: url, options: .atomic)
    }

    private func ensureInside(_ url: URL) throws {
        let root = directory.standardizedFileURL.path
        let path = url.standardizedFileURL.deletingLastPathComponent().path
        guard path == root else { throw SidebarStoreError.outsideStore }
        let name = url.lastPathComponent
        guard name == Self.fileName || name.hasPrefix("sidebar-unreadable-") else {
            throw SidebarStoreError.outsideStore
        }
    }

}

private struct StoreFormatError: Error {}

private struct StoredSidebar: Codable {
    var version: Int
    var layout: SidebarLayout
    var previousLayout: SidebarLayout?
    var appliedTemplateName: String?
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
