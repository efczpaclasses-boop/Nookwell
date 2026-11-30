import Foundation

public struct FolderFacts: Equatable, Sendable {
    /// Immediate children, not counting hidden names. Nil when the folder could not be read.
    public var itemCount: Int?
    /// Bytes of files inside the folder, including subfolders. Nil when the walk did not finish.
    public var totalBytes: Int64?
    public var sizeReady: Bool
    /// Up to three file names, in Finder order, for the small previews on a folder tile.
    public var previewNames: [String]

    public static let unknown = FolderFacts(itemCount: nil, totalBytes: nil, sizeReady: false, previewNames: [])
}

/// Counts one folder off the main thread. The size walk stops when cancelled or when it passes `entryCap`,
/// so opening Home never turns into a full-disk scan. A stopped walk leaves the size unknown.
public struct FolderMeasure: Sendable {
    public var entryCap: Int

    public init(entryCap: Int = 8_000) {
        self.entryCap = entryCap
    }

    public func inspect(_ url: URL, shouldCancel: @escaping @Sendable () -> Bool = { false }) -> FolderFacts {
        let url = FolderURL.normalize(url)
        let fm = FileManager()
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey, .fileSizeKey, .nameKey
        ]
        guard let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: []) else {
            return .unknown
        }
        var visible: [(name: String, isDirectory: Bool)] = []
        visible.reserveCapacity(children.count)
        for child in children {
            guard let values = try? child.resourceValues(forKeys: keys) else { continue }
            let name = child.lastPathComponent
            if name.isEmpty || name.hasPrefix(".") || values.isHidden == true { continue }
            let directory = (values.isDirectory ?? false) && !(values.isPackage ?? false)
            visible.append((name, directory))
        }
        let count = visible.count
        let preview = visible
            .filter { !$0.isDirectory }
            .map(\.name)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let previewNames = Array(preview.prefix(3))

        if shouldCancel() {
            return FolderFacts(itemCount: count, totalBytes: nil, sizeReady: false, previewNames: previewNames)
        }

        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else {
            return FolderFacts(itemCount: count, totalBytes: nil, sizeReady: false, previewNames: previewNames)
        }

        var total: Int64 = 0
        var seen = 0
        while let item = enumerator.nextObject() as? URL {
            if shouldCancel() || seen >= entryCap {
                return FolderFacts(itemCount: count, totalBytes: nil, sizeReady: false, previewNames: previewNames)
            }
            seen += 1
            guard let values = try? item.resourceValues(forKeys: keys) else { continue }
            if values.isPackage == true {
                enumerator.skipDescendants()
                continue
            }
            if values.isSymbolicLink == true { continue }
            if values.isDirectory == true { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return FolderFacts(itemCount: count, totalBytes: total, sizeReady: true, previewNames: previewNames)
    }
}
