import Foundation

/// Back / forward / up for one window. Opening a folder drops the forward list.
public struct NavigationHistory: Equatable, Sendable {
    public private(set) var back: [URL]
    public private(set) var current: URL
    public private(set) var forward: [URL]

    public init(current: URL) {
        self.back = []
        self.current = FolderURL.normalize(current)
        self.forward = []
    }

    public var canGoBack: Bool { !back.isEmpty }
    public var canGoForward: Bool { !forward.isEmpty }
    public var canGoUp: Bool { parent.path != current.path }

    public var parent: URL {
        FolderURL.normalize(current.deletingLastPathComponent())
    }

    /// Moves to `url`. Returns false when it is already the current folder.
    @discardableResult
    public mutating func open(_ url: URL) -> Bool {
        let next = FolderURL.normalize(url)
        guard next.path != current.path else { return false }
        back.append(current)
        current = next
        forward.removeAll()
        return true
    }

    @discardableResult
    public mutating func goBack() -> Bool {
        guard let previous = back.popLast() else { return false }
        forward.append(current)
        current = previous
        return true
    }

    @discardableResult
    public mutating func goForward() -> Bool {
        guard let next = forward.popLast() else { return false }
        back.append(current)
        current = next
        return true
    }

    @discardableResult
    public mutating func goUp() -> Bool {
        guard canGoUp else { return false }
        return open(parent)
    }
}
