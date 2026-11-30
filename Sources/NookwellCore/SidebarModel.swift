import Foundation

/// One row in the sidebar. The app opens Home and Downloads as real folders; this model does not touch the disk.
public enum SidebarItem: String, CaseIterable, Identifiable, Hashable, Sendable {
    case home
    case workspaces
    case downloads

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: return "Home"
        case .workspaces: return "Workspaces"
        case .downloads: return "Downloads"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch self {
        case .home: return "house"
        case .workspaces: return "square.stack"
        case .downloads: return "arrow.down.circle"
        }
    }

    /// Short line shown on the placeholder page until the real view lands.
    public var placeholderMessage: String {
        switch self {
        case .home: return "Search, widgets and recent files will live here."
        case .workspaces: return "Gather files from anywhere into a workspace. Nothing gets moved."
        case .downloads: return "Your Downloads, with a tidy-up you can preview and undo."
        }
    }
}

public struct SidebarSection: Identifiable, Equatable, Sendable {
    public let title: String?
    public let items: [SidebarItem]
    public var id: String { title ?? "top" }
}

/// Sidebar order follows SPEC.md §1: Home, then Workspaces, then Favourites (Downloads).
public struct SidebarModel: Equatable, Sendable {
    public let sections: [SidebarSection]
    public var selection: SidebarItem

    public init(selection: SidebarItem = .home) {
        self.sections = [
            SidebarSection(title: nil, items: [.home]),
            SidebarSection(title: "Workspaces", items: [.workspaces]),
            SidebarSection(title: "Favourites", items: [.downloads])
        ]
        self.selection = selection
    }

    public var allItems: [SidebarItem] { sections.flatMap(\.items) }

    /// Selecting something that is not in the sidebar leaves the selection unchanged.
    @discardableResult
    public mutating func select(_ item: SidebarItem) -> Bool {
        guard allItems.contains(item) else { return false }
        selection = item
        return true
    }
}
