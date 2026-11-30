import Foundation

/// Where a top-level item will go. The raw value is the folder name created inside the tidy root.
public enum TidyCompartment: String, CaseIterable, Codable, Sendable {
    case screenshots = "Screenshots"
    case images = "Images"
    case videos = "Videos"
    case audio = "Audio"
    case pdfs = "PDFs"
    case documents = "Documents"
    case archives = "Archives"
    case installers = "Installers"
    case code = "Code"
    case other = "Other"
    case duplicates = "Exact copies"

    public static func matchesDestination(_ name: String) -> Bool {
        allCases.contains { $0.rawValue.caseInsensitiveCompare(name) == .orderedSame }
    }

    static func forFile(kind: FileKind, name: String) -> TidyCompartment {
        if kind == .image, ScreenshotNames.matches(name) { return .screenshots }
        switch kind {
        case .image: return .images
        case .video: return .videos
        case .audio: return .audio
        case .pdf: return .pdfs
        case .document: return .documents
        case .archive: return .archives
        case .installer: return .installers
        case .code: return .code
        case .other: return .other
        }
    }
}

enum ScreenshotNames {
    /// English macOS names: "Screenshot 2026-11-30 …" or "Screen Recording 2026-11-30 …".
    static func matches(_ filename: String) -> Bool {
        let base = (filename as NSString).deletingPathExtension
        let folded = base.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
        for prefix in ["screenshot ", "screen shot ", "screen recording "] {
            guard folded.hasPrefix(prefix) else { continue }
            let rest = folded.dropFirst(prefix.count)
            if rest.first?.isNumber == true { return true }
        }
        return false
    }
}

public enum TidySkipReason: String, Equatable, Sendable, Codable {
    case hidden
    case partialDownload
    case stillChanging
    case symbolicLink
    case unreadable
    /// Every existing top-level folder stays where it is. Tidy never moves one.
    case existingFolder = "existing folder, left in place"
}

public struct TidySkipped: Equatable, Sendable {
    public var name: String
    public var path: String
    public var reason: TidySkipReason
}

public struct TidyPlannedMove: Equatable, Sendable, Identifiable {
    public var name: String
    public var sourcePath: String
    public var compartment: TidyCompartment
    public var byteSize: Int64
    public var isDirectory: Bool
    /// Folder under the tidy root. A user folder name, a kind folder, or "Exact copies".
    public var destinationFolder: String
    /// Unticked rows and "Leave here" stay out of the move.
    public var included: Bool
    /// Preferred destination, relative to the tidy root. A clash at move time may add " 2".
    public var proposedRelativePath: String
    public var id: String { sourcePath }

    public var reason: String?

    public init(name: String, sourcePath: String, compartment: TidyCompartment, byteSize: Int64, isDirectory: Bool, destinationFolder: String, included: Bool, proposedRelativePath: String, reason: String?) {
        self.name = name
        self.sourcePath = sourcePath
        self.compartment = compartment
        self.byteSize = byteSize
        self.isDirectory = isDirectory
        self.destinationFolder = destinationFolder
        self.included = included
        self.proposedRelativePath = proposedRelativePath
        self.reason = reason
    }
}

public struct TidyCompartmentCount: Equatable, Sendable {
    public var compartment: TidyCompartment
    public var count: Int
    public var totalBytes: Int64
}

/// A pure description of a tidy. Building one only reads the folder.
public struct TidyPlan: Equatable, Sendable {
    public var root: String
    public var moves: [TidyPlannedMove]
    public var skipped: [TidySkipped]
    public var counts: [TidyCompartmentCount]
    /// Folders emptied by an approved merge. Removed only when empty, and recreated on undo.
    public var removals: [String]

    public init(root: String, moves: [TidyPlannedMove], skipped: [TidySkipped], counts: [TidyCompartmentCount], removals: [String]) {
        self.root = root
        self.moves = moves
        self.skipped = skipped
        self.counts = counts
        self.removals = removals
    }

    public var fileCount: Int { moves.reduce(0) { $0 + ($1.isDirectory ? 0 : 1) } }
}

public enum TidyNames {
    /// "a.pdf" then "a 2.pdf", "a 3.pdf". The number sits before the extension (S11).
    public static func numbered(_ name: String, _ number: Int) -> String {
        let ns = name as NSString
        let ext = ns.pathExtension
        let stem = ns.deletingPathExtension
        if ext.isEmpty { return "\(stem) \(number)" }
        return "\(stem) \(number).\(ext)"
    }

    public static func avoidingClash(_ name: String, taken: Set<String>) -> String {
        let folded = Set(taken.map { $0.lowercased() })
        if !folded.contains(name.lowercased()) { return name }
        var number = 2
        while folded.contains(numbered(name, number).lowercased()) {
            number += 1
            if number > 10_000 { break }
        }
        return numbered(name, number)
    }
}

public enum TidyError: Error, Equatable {
    case unreadable(String)
    case outsideRoot
    case journalRefused
}

/// Reads one folder's top level and describes the moves. It creates, renames and deletes nothing.
public struct TidyPlanner: Sendable {
    public var now: Date
    /// Files modified more recently than this are left alone (S12). Folders are not held back.
    public var recentWindow: TimeInterval
    public var meter: TidyHashMeter?

    public init(now: Date = Date(), recentWindow: TimeInterval = 60, meter: TidyHashMeter? = nil) {
        self.now = now
        self.recentWindow = recentWindow
        self.meter = meter
    }

    public func plan(folder: URL) throws -> TidyPlan {
        let root = TidyPaths.standardized(folder)
        let rootURL = URL(fileURLWithPath: root, isDirectory: true)
        let fm = FileManager.default
        let urls: [URL]
        do {
            urls = try fm.contentsOfDirectory(
                at: rootURL,
                includingPropertiesForKeys: [
                    .isDirectoryKey, .isHiddenKey, .isSymbolicLinkKey,
                    .contentModificationDateKey, .fileSizeKey
                ],
                options: []
            )
        } catch {
            throw TidyError.unreadable(root)
        }

        var skipped: [TidySkipped] = []
        var files: [Candidate] = []

        for url in urls.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            let name = url.lastPathComponent
            let path = TidyPaths.standardized(url)
            guard TidyPaths.contains(path, in: root) else { continue }
            let values = try? url.resourceValues(forKeys: [
                .isDirectoryKey, .isHiddenKey, .isSymbolicLinkKey,
                .contentModificationDateKey, .fileSizeKey
            ])
            if values?.isSymbolicLink == true {
                skipped.append(TidySkipped(name: name, path: path, reason: .symbolicLink))
                continue
            }
            if name.hasPrefix(".") || values?.isHidden == true {
                skipped.append(TidySkipped(name: name, path: path, reason: .hidden))
                continue
            }
            let isDirectory = values?.isDirectory == true
            if Self.isPartial(name: name, isDirectory: isDirectory) {
                skipped.append(TidySkipped(name: name, path: path, reason: .partialDownload))
                continue
            }
            if isDirectory {
                skipped.append(TidySkipped(name: name, path: path, reason: .existingFolder))
                continue
            }
            if let modified = values?.contentModificationDate,
               now.timeIntervalSince(modified) < recentWindow {
                skipped.append(TidySkipped(name: name, path: path, reason: .stillChanging))
                continue
            }
            let size = Int64(values?.fileSize ?? 0)
            let dates = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
            let birth = dates?.creationDate
            let modified = dates?.contentModificationDate
            let created: Date
            if let birth, let modified, birth > modified {
                created = modified
            } else {
                created = birth ?? modified ?? .distantPast
            }
            files.append(Candidate(name: name, path: path, url: url, byteSize: size, isDirectory: false, created: created))
        }

        let duplicatePaths = duplicatePaths(among: files, skipped: &skipped, meter: meter)
        var moves: [TidyPlannedMove] = []
        for file in files where !skipped.contains(where: { $0.path == file.path }) {
            let compartment: TidyCompartment
            if duplicatePaths.contains(file.path) {
                compartment = .duplicates
            } else {
                compartment = TidyCompartment.forFile(kind: kind(of: file), name: file.name)
            }
            moves.append(move(file, compartment: compartment))
        }
        moves.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        skipped.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return TidyPlan(root: root, moves: moves, skipped: skipped, counts: counts(for: moves), removals: [])
    }

    private func move(_ item: Candidate, compartment: TidyCompartment) -> TidyPlannedMove {
        TidyPlannedMove(
            name: item.name,
            sourcePath: item.path,
            compartment: compartment,
            byteSize: item.byteSize,
            isDirectory: item.isDirectory,
            destinationFolder: compartment.rawValue,
            included: true,
            proposedRelativePath: "\(compartment.rawValue)/\(item.name)",
            reason: nil
        )
    }

    private func counts(for moves: [TidyPlannedMove]) -> [TidyCompartmentCount] {
        TidyCompartment.allCases.compactMap { compartment in
            let items = moves.filter { $0.compartment == compartment }
            guard !items.isEmpty else { return nil }
            let bytes = items.reduce(Int64(0)) { $0 + $1.byteSize }
            return TidyCompartmentCount(compartment: compartment, count: items.count, totalBytes: bytes)
        }
    }

    /// Same-size files are hashed. The oldest copy stays with its kind; the rest are exact copies.
    private func duplicatePaths(among files: [Candidate], skipped: inout [TidySkipped], meter: TidyHashMeter?) -> Set<String> {
        var bySize: [Int64: [Candidate]] = [:]
        for file in files {
            bySize[file.byteSize, default: []].append(file)
        }
        var extras: Set<String> = []
        for group in bySize.values where group.count > 1 {
            var byHash: [[UInt8]: [Candidate]] = [:]
            for file in group {
                do {
                    let digest = try FileDigest.sha256(of: file.url)
                    meter?.note()
                    byHash[digest, default: []].append(file)
                } catch {
                    skipped.append(TidySkipped(name: file.name, path: file.path, reason: .unreadable))
                }
            }
            for same in byHash.values where same.count > 1 {
                let ordered = same.sorted { lhs, rhs in
                    if lhs.created != rhs.created { return lhs.created < rhs.created }
                    return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                }
                for extra in ordered.dropFirst() {
                    extras.insert(extra.path)
                }
            }
        }
        return extras
    }

    private func kind(of file: Candidate) -> FileKind {
        let header = file.header(maxBytes: 4096)
        let trailer = KindClassifier.fileExtension(of: file.name) == "dmg" ? file.tail(maxBytes: 512) : nil
        let typeID = file.typeIdentifier
        if let trailer, TidyContent.trailerIsDiskImage(trailer) { return .installer }
        return KindClassifier.kind(filename: file.name, typeIdentifier: typeID, header: header)
    }

    private static func isPartial(name: String, isDirectory: Bool) -> Bool {
        let ext = KindClassifier.fileExtension(of: name)
        if Self.partialExtensions.contains(ext) { return true }
        if isDirectory, name.lowercased().hasSuffix(".download") { return true }
        return false
    }

    private static let partialExtensions: Set<String> = ["crdownload", "download", "part", "partial"]
}

private struct Candidate {
    var name: String
    var path: String
    var url: URL
    var byteSize: Int64
    var isDirectory: Bool
    var created: Date

    func header(maxBytes: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: maxBytes)
    }

    func tail(maxBytes: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let length = (try? handle.seekToEnd()) ?? 0
        let start = length > UInt64(maxBytes) ? length - UInt64(maxBytes) : 0
        try? handle.seek(toOffset: start)
        return try? handle.readToEnd()
    }

    var typeIdentifier: String? {
        #if canImport(UniformTypeIdentifiers)
        return try? url.resourceValues(forKeys: [.typeIdentifierKey]).typeIdentifier
        #else
        return nil
        #endif
    }
}

public final class TidyHashMeter: @unchecked Sendable {
    public private(set) var hashed = 0
    public init() {}
    public func note() { hashed += 1 }
}

enum TidyContent {
    static func trailerIsDiskImage(_ data: Data) -> Bool {
        data.range(of: Data("koly".utf8)) != nil
    }
}

enum TidyPaths {
    static func standardized(_ url: URL) -> String {
        var path = url.standardizedFileURL.path
        if path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }

    static func contains(_ path: String, in root: String) -> Bool {
        if path == root { return true }
        let prefix = root.hasSuffix("/") ? root : root + "/"
        return path.hasPrefix(prefix)
    }
}
