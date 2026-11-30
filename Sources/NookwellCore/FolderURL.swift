import Foundation

/// File URLs used as folders. Trailing slashes and "." / ".." are folded away so history can compare paths.
public enum FolderURL {
    public static func normalize(_ url: URL) -> URL {
        var path = url.standardizedFileURL.path
        if path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        if path.isEmpty { path = "/" }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}

public struct PathCrumb: Hashable, Identifiable, Sendable {
    public let url: URL
    public let title: String
    public var id: String { url.path }

    public init(url: URL, title: String) {
        self.url = url
        self.title = title
    }
}

/// Breadcrumb from the volume root to `url`. The root title is supplied by the caller (the volume's name).
public func pathCrumbs(for url: URL, rootTitle: String) -> [PathCrumb] {
    let url = FolderURL.normalize(url)
    var crumbs: [PathCrumb] = []
    var path = ""
    for part in url.pathComponents {
        if part == "/" {
            path = "/"
            crumbs.append(PathCrumb(
                url: FolderURL.normalize(URL(fileURLWithPath: "/", isDirectory: true)),
                title: rootTitle
            ))
            continue
        }
        path = path == "/" ? "/\(part)" : "\(path)/\(part)"
        crumbs.append(PathCrumb(
            url: FolderURL.normalize(URL(fileURLWithPath: path, isDirectory: true)),
            title: part
        ))
    }
    return crumbs
}

/// Turns what the user typed in Go to Folder into a file URL. Does not look at the disk.
public enum FolderPath {
    public static func resolve(_ text: String, current: URL, home: URL) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return nil }
        let home = FolderURL.normalize(home)
        let current = FolderURL.normalize(current)
        if trimmed == "~" { return home }
        if trimmed.hasPrefix("~/") {
            let rest = String(trimmed.dropFirst(2))
            guard !rest.isEmpty else { return home }
            return FolderURL.normalize(home.appendingPathComponent(rest, isDirectory: true))
        }
        if trimmed.hasPrefix("/") {
            return FolderURL.normalize(URL(fileURLWithPath: trimmed, isDirectory: true))
        }
        return FolderURL.normalize(current.appendingPathComponent(trimmed, isDirectory: true))
    }
}
