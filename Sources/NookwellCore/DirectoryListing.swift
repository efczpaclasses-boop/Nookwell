import Foundation
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

public struct FileSystemItem: Equatable, Hashable, Sendable {
    public var name: String
    public var isDirectory: Bool
    public var isHidden: Bool
    public var byteSize: Int64?
    public var typeIdentifier: String?

    public init(name: String, isDirectory: Bool, isHidden: Bool, byteSize: Int64?, typeIdentifier: String?) {
        self.name = name
        self.isDirectory = isDirectory
        self.isHidden = isHidden
        self.byteSize = byteSize
        self.typeIdentifier = typeIdentifier
    }
}

public enum FolderReadFailure: Equatable, Sendable {
    case permissionDenied
    case missing
    case notAFolder
    case unreadable

    public static func classify(_ error: Error) -> FolderReadFailure {
        classify(error, depth: 0)
    }

    private static func classify(_ error: Error, depth: Int) -> FolderReadFailure {
        if depth > 4 { return .unreadable }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain {
            switch ns.code {
            case NSFileReadNoPermissionError, NSFileWriteNoPermissionError:
                return .permissionDenied
            case NSFileReadNoSuchFileError, NSFileNoSuchFileError:
                return .missing
            default:
                break
            }
        }
        if ns.domain == NSPOSIXErrorDomain {
            switch ns.code {
            case Int(EACCES), Int(EPERM):
                return .permissionDenied
            case Int(ENOENT):
                return .missing
            case Int(ENOTDIR):
                return .notAFolder
            default:
                break
            }
        }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error {
            let mapped = classify(underlying, depth: depth + 1)
            if mapped != .unreadable { return mapped }
        }
        return .unreadable
    }
}

public enum DirectoryReadResult: Equatable, Sendable {
    case listing([FileSystemItem], bytesAvailable: Int64?)
    case failure(FolderReadFailure)
}

public protocol DirectoryReading: Sendable {
    func read(at url: URL) -> DirectoryReadResult
}

/// Shallow listing of one folder. Packages are files, so a double-click opens them instead of stepping inside.
public struct LocalDirectoryReader: DirectoryReading, Sendable {
    public init() {}

    public func read(at url: URL) -> DirectoryReadResult {
        let url = FolderURL.normalize(url)
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return .failure(.missing)
        }
        guard isDirectory.boolValue else { return .failure(.notAFolder) }
        do {
            let items = try list(url, fileManager: fm)
            return .listing(items, bytesAvailable: volumeFreeBytes(url))
        } catch {
            return .failure(FolderReadFailure.classify(error))
        }
    }

    private func volumeFreeBytes(_ url: URL) -> Int64? {
        #if os(macOS)
        return try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        #else
        return nil
        #endif
    }

    private func list(_ url: URL, fileManager: FileManager) throws -> [FileSystemItem] {
        var keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey,
            .fileSizeKey, .nameKey
        ]
        #if canImport(UniformTypeIdentifiers)
        keys.insert(.contentTypeKey)
        #endif
        let urls = try fileManager.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: []
        )
        var items: [FileSystemItem] = []
        items.reserveCapacity(urls.count)
        for itemURL in urls {
            guard let values = try? itemURL.resourceValues(forKeys: keys) else { continue }
            let name = itemURL.lastPathComponent
            if name.isEmpty || name == "." || name == ".." { continue }
            let package = values.isPackage ?? false
            let directory = (values.isDirectory ?? false) && !package
            let hidden = (values.isHidden ?? false) || name.hasPrefix(".")
            let size: Int64? = directory ? nil : Int64(values.fileSize ?? 0)
            items.append(FileSystemItem(
                name: name,
                isDirectory: directory,
                isHidden: hidden,
                byteSize: size,
                typeIdentifier: contentTypeIdentifier(values)
            ))
        }
        return items
    }

    private func contentTypeIdentifier(_ values: URLResourceValues) -> String? {
        #if canImport(UniformTypeIdentifiers)
        return values.contentType?.identifier
        #else
        return nil
        #endif
    }
}

public enum FolderProbe {
    public static func isFolder(_ url: URL, fileManager: FileManager = .default) -> Bool {
        var isDirectory: ObjCBool = false
        let exists = fileManager.fileExists(
            atPath: FolderURL.normalize(url).path,
            isDirectory: &isDirectory
        )
        return exists && isDirectory.boolValue
    }
}
