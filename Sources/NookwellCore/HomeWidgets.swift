import Foundation

/// What a card drag is allowed to do. Copy only, so dropping it in Finder cannot move the file.
public struct DragOffer: OptionSet, Equatable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let copy = DragOffer(rawValue: 1 << 0)
    public static let move = DragOffer(rawValue: 1 << 1)
    public static let link = DragOffer(rawValue: 1 << 2)
    public static let generic = DragOffer(rawValue: 1 << 3)

    /// Inside the app and outside it. Modifiers must not add move.
    public static func cardDrag() -> DragOffer { .copy }
}

public enum HomeWidgetKind: String, Codable, CaseIterable, Sendable {
    case storage, downloads, pinned, recent, clock, workspaces

    public var title: String {
        switch self {
        case .storage: return "Storage overview"
        case .downloads: return "Downloads"
        case .pinned: return "Pinned folder"
        case .recent: return "Recent files"
        case .clock: return "Clock"
        case .workspaces: return "Workspaces"
        }
    }

    public var blurb: String {
        switch self {
        case .storage: return "Free space on this Mac and your drives."
        case .downloads: return "Loose files added to Downloads in the last 7 days."
        case .pinned: return "A folder you choose, with its count and size."
        case .recent: return "The last few files you opened."
        case .clock: return "The time, the date and the week number."
        case .workspaces: return "A place for workspaces, later."
        }
    }

    public var span: Int { self == .storage ? 2 : 1 }
    public var limit: Int { self == .pinned ? 3 : 1 }
    public var wide: Bool { span == 2 }
}

public struct HomeWidget: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: HomeWidgetKind
    public var pinnedPath: String?
    public var pinnedName: String?

    public init(id: UUID = UUID(), kind: HomeWidgetKind, pinnedPath: String? = nil, pinnedName: String? = nil) {
        self.id = id
        self.kind = kind
        self.pinnedPath = pinnedPath
        self.pinnedName = pinnedName
    }
}

public enum PinnedLook: Equatable, Sendable {
    case choose
    case ready(name: String, path: String)
    case missing(name: String, path: String)
}

public struct HomeBoard: Equatable, Sendable {
    public static let maxWidgets = 9
    public static let fullReason = "Home is full: remove one first"
    public var widgets: [HomeWidget]

    public init(widgets: [HomeWidget]) {
        self.widgets = widgets
    }

    public static func fresh() -> HomeBoard {
        HomeBoard(widgets: [
            HomeWidget(kind: .storage),
            HomeWidget(kind: .downloads),
            HomeWidget(kind: .pinned)
        ])
    }

    public var isFull: Bool { widgets.count >= Self.maxWidgets }

    public func canAdd(_ kind: HomeWidgetKind) -> Bool {
        guard !isFull else { return false }
        return widgets.filter { $0.kind == kind }.count < kind.limit
    }

    @discardableResult
    public mutating func add(_ kind: HomeWidgetKind, pinnedPath: String? = nil, pinnedName: String? = nil) -> Bool {
        guard canAdd(kind) else { return false }
        if kind == .pinned, pinnedPath == nil { return false }
        widgets.append(HomeWidget(kind: kind, pinnedPath: pinnedPath, pinnedName: pinnedName))
        return true
    }

    @discardableResult
    public mutating func remove(id: UUID) -> Bool {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return false }
        widgets.remove(at: index)
        return true
    }

    @discardableResult
    public mutating func place(_ id: UUID, before target: UUID) -> Bool {
        guard id != target, let from = widgets.firstIndex(where: { $0.id == id }) else { return false }
        let widget = widgets.remove(at: from)
        guard let index = widgets.firstIndex(where: { $0.id == target }) else {
            widgets.insert(widget, at: min(from, widgets.count))
            return false
        }
        widgets.insert(widget, at: index)
        return true
    }

    @discardableResult
    public mutating func move(id: UUID, direction: Int) -> Bool {
        guard direction != 0, let index = widgets.firstIndex(where: { $0.id == id }) else { return false }
        let target = index + (direction < 0 ? -1 : 1)
        guard widgets.indices.contains(target) else { return false }
        widgets.swapAt(index, target)
        return true
    }

    public mutating func reset() {
        widgets = Self.fresh().widgets
    }

    public func pinnedLook(id: UUID, exists: (String) -> Bool) -> PinnedLook {
        guard let widget = widgets.first(where: { $0.id == id }), widget.kind == .pinned else { return .choose }
        guard let path = widget.pinnedPath, !path.isEmpty else { return .choose }
        let name = widget.pinnedName ?? URL(fileURLWithPath: path).lastPathComponent
        return exists(path) ? .ready(name: name, path: path) : .missing(name: name, path: path)
    }

    /// Reading order. A wide widget that does not fit on the current row starts the next one.
    public func rows() -> [[HomeWidget]] {
        var rows: [[HomeWidget]] = []
        var current: [HomeWidget] = []
        var used = 0
        for widget in widgets {
            if used + widget.kind.span > 3 {
                if !current.isEmpty { rows.append(current) }
                current = [widget]
                used = widget.kind.span
            } else {
                current.append(widget)
                used += widget.kind.span
            }
        }
        if !current.isEmpty { rows.append(current) }
        return rows
    }
}

public struct HomeEditor: Equatable, Sendable {
    public private(set) var board: HomeBoard
    public private(set) var undoStack: [HomeBoard] = []
    public private(set) var redoStack: [HomeBoard] = []
    public static let undoLimit = 40

    public init(board: HomeBoard = .fresh()) {
        self.board = board
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    @discardableResult
    public mutating func commit(_ body: (inout HomeBoard) -> Bool) -> Bool {
        var copy = board
        guard body(&copy), copy != board else { return false }
        undoStack.append(board)
        if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
        redoStack.removeAll()
        board = copy
        return true
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(board)
        board = previous
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(board)
        board = next
        return true
    }

    @discardableResult
    public mutating func add(_ kind: HomeWidgetKind, pinnedPath: String? = nil, pinnedName: String? = nil) -> Bool {
        commit { $0.add(kind, pinnedPath: pinnedPath, pinnedName: pinnedName) }
    }

    @discardableResult
    public mutating func remove(id: UUID) -> Bool {
        commit { $0.remove(id: id) }
    }

    @discardableResult
    public mutating func move(id: UUID, direction: Int) -> Bool {
        commit { $0.move(id: id, direction: direction) }
    }

    @discardableResult
    public mutating func place(_ id: UUID, before target: UUID) -> Bool {
        commit { $0.place(id, before: target) }
    }

    @discardableResult
    public mutating func retarget(_ id: UUID, path: String, name: String) -> Bool {
        commit { board in
            guard let index = board.widgets.firstIndex(where: { $0.id == id }) else { return false }
            board.widgets[index].pinnedPath = path
            board.widgets[index].pinnedName = name
            return true
        }
    }

    public mutating func reset() {
        commit { board in
            board.reset()
            return true
        }
    }
}

public struct DownloadEntry: Equatable, Sendable {
    public var isDirectory: Bool
    public var isHidden: Bool
    public var added: Date?

    public init(isDirectory: Bool, isHidden: Bool, added: Date?) {
        self.isDirectory = isDirectory
        self.isHidden = isHidden
        self.added = added
    }
}

public enum DownloadsTally {
    /// Loose files directly in Downloads, added within the last 7 days. Folders are not counted.
    public static func looseNewCount(_ entries: [DownloadEntry], now: Date, days: Int = 7) -> Int {
        let cutoff = now.addingTimeInterval(-Double(days) * 24 * 60 * 60)
        return entries.reduce(into: 0) { count, entry in
            guard !entry.isDirectory, !entry.isHidden, let added = entry.added, added >= cutoff else { return }
            count += 1
        }
    }
}

public struct OpenedFile: Equatable, Sendable, Identifiable {
    public var path: String
    public var name: String
    public var lastUsed: Date
    public var id: String { path }

    public init(path: String, name: String, lastUsed: Date) {
        self.path = path
        self.name = name
        self.lastUsed = lastUsed
    }
}

public enum RecentFiles {
    public static func newest(_ files: [OpenedFile], limit: Int) -> [OpenedFile] {
        guard limit > 0 else { return [] }
        return Array(files.sorted { $0.lastUsed > $1.lastUsed }.prefix(limit))
    }

    public static func relative(_ date: Date, now: Date, calendar: Calendar) -> String {
        let time = clockTime(date, calendar: calendar, twentyFourHour: true)
        if calendar.isDate(date, inSameDayAs: now) { return "Today \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday \(time)"
        }
        let day = calendar.component(.day, from: date)
        let month = calendar.shortMonthSymbols[calendar.component(.month, from: date) - 1]
        let year = calendar.component(.year, from: date)
        return "\(day) \(month) \(year)"
    }

    private static func clockTime(_ date: Date, calendar: Calendar, twentyFourHour: Bool) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        if twentyFourHour { return String(format: "%02d:%02d", hour, minute) }
        let wrapped = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%d:%02d %@", wrapped, minute, hour < 12 ? "am" : "pm")
    }
}

public struct ClockReading: Equatable, Sendable {
    public var time: String
    public var weekday: String
    public var dateLine: String
    public var week: String
}

public enum ClockFace {
    public static func describe(date: Date, calendar: Calendar, twentyFourHour: Bool) -> ClockReading {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let time: String
        if twentyFourHour {
            time = String(format: "%02d:%02d", hour, minute)
        } else {
            let wrapped = hour % 12 == 0 ? 12 : hour % 12
            time = String(format: "%d:%02d %@", wrapped, minute, hour < 12 ? "am" : "pm")
        }
        let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]
        let day = calendar.component(.day, from: date)
        let month = calendar.shortMonthSymbols[calendar.component(.month, from: date) - 1]
        let year = calendar.component(.year, from: date)
        let week = calendar.component(.weekOfYear, from: date)
        return ClockReading(time: time, weekday: weekday, dateLine: "\(day) \(month) \(year)", week: "Week \(week)")
    }
}

public enum VolumeMath {
    public static func usedFraction(free: Int64, total: Int64) -> Double {
        guard total > 0, free >= 0 else { return 0 }
        return min(1, max(0, Double(total - min(free, total)) / Double(total)))
    }
}

public enum HomeLoad: Equatable, Sendable {
    case loaded(HomeBoard)
    case missing(HomeBoard)
    case replacedWithDefault(HomeBoard)
}

public struct HomeStore: Sendable {
    public let directory: URL
    public static let fileName = "widgets.json"
    public static let formatVersion = 1

    public init(directory: URL) {
        self.directory = directory
    }

    public var fileURL: URL { directory.appendingPathComponent(Self.fileName) }

    public func load() -> HomeLoad {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return .missing(.fresh()) }
        do {
            let data = try Data(contentsOf: fileURL)
            let stored = try JSONDecoder().decode(StoredHome.self, from: data)
            guard stored.version == Self.formatVersion else { throw HomeStoreError.unreadable }
            let widgets = stored.widgets.compactMap { item -> HomeWidget? in
                guard let kind = HomeWidgetKind(rawValue: item.kind) else { return nil }
                return HomeWidget(id: item.id, kind: kind, pinnedPath: item.pinnedPath, pinnedName: item.pinnedName)
            }
            return .loaded(HomeBoard(widgets: widgets))
        } catch {
            archive()
            return .replacedWithDefault(.fresh())
        }
    }

    public func save(_ board: HomeBoard) throws {
        let stored = StoredHome(
            version: Self.formatVersion,
            widgets: board.widgets.map {
                StoredWidget(id: $0.id, kind: $0.kind.rawValue, pinnedPath: $0.pinnedPath, pinnedName: $0.pinnedName)
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(stored)
        try write(data, to: fileURL)
    }

    private func archive() {
        guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else { return }
        let backup = directory.appendingPathComponent("widgets-unreadable-\(UUID().uuidString).json")
        try? write(data, to: backup)
    }

    private func write(_ data: Data, to url: URL) throws {
        let root = directory.standardizedFileURL.path
        let parent = url.standardizedFileURL.deletingLastPathComponent().path
        guard parent == root else { throw HomeStoreError.outsideStore }
        let name = url.lastPathComponent
        guard name == Self.fileName || name.hasPrefix("widgets-unreadable-") else { throw HomeStoreError.outsideStore }
        try data.write(to: url, options: .atomic)
    }
}

public enum HomeStoreError: Error, Equatable {
    case outsideStore
    case unreadable
}

private struct StoredHome: Codable {
    var version: Int
    var widgets: [StoredWidget]
}

private struct StoredWidget: Codable {
    var id: UUID
    var kind: String
    var pinnedPath: String?
    var pinnedName: String?
}
