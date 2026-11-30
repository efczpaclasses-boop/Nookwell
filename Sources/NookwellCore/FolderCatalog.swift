import Foundation

public struct CatalogItem: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case folder
        case file(FileKind)
    }

    public let name: String
    public let kind: Kind
    public let byteSize: Int64?

    public var id: String { name }
    public var isFolder: Bool {
        if case .folder = kind { return true }
        return false
    }
    public var fileKind: FileKind? {
        if case .file(let kind) = kind { return kind }
        return nil
    }

    public init(name: String, kind: Kind, byteSize: Int64?) {
        self.name = name
        self.kind = kind
        self.byteSize = byteSize
    }
}

/// One folder, split into folders and files. Hidden items are left out unless asked for.
/// Order is folders first, then name via `localizedStandardCompare` (the Finder order, so "2" comes before "10").
public struct FolderCatalog: Equatable, Sendable {
    public let folders: [CatalogItem]
    public let files: [CatalogItem]

    public init(items: [FileSystemItem], includeHidden: Bool = false) {
        let visible = items.filter { includeHidden || !$0.isHidden }
        let sorted = visible.sorted(by: Self.foldersFirst)
        var folders: [CatalogItem] = []
        var files: [CatalogItem] = []
        for item in sorted {
            if item.isDirectory {
                folders.append(CatalogItem(name: item.name, kind: .folder, byteSize: nil))
            } else {
                let kind = KindClassifier.kind(filename: item.name, typeIdentifier: item.typeIdentifier)
                files.append(CatalogItem(name: item.name, kind: .file(kind), byteSize: item.byteSize))
            }
        }
        self.folders = folders
        self.files = files
    }

    public static func foldersFirst(_ a: FileSystemItem, _ b: FileSystemItem) -> Bool {
        if a.isDirectory != b.isDirectory { return a.isDirectory }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
}
