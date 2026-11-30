import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct TidyFailure: Equatable, Sendable {
    public var path: String
    public var message: String
}

public struct TidyPerformReport: Equatable, Sendable {
    public var journalURL: URL?
    public var moved: [String]
    /// Set when a move could not be done. Earlier moves in `moved` did complete.
    public var stopped: TidyFailure?
}

public enum TidyUndoSkipReason: String, Equatable, Sendable {
    case missing
    case changed
    case failed
    case outsideRoot
}

public struct TidyUndoSkip: Equatable, Sendable {
    public var path: String
    public var reason: TidyUndoSkipReason
}

public struct TidyUndoRename: Equatable, Sendable {
    /// The original path, which was already taken.
    public var blockedPath: String
    /// Where the file was put instead, with a " 2" style name.
    public var restoredTo: String
}

public struct TidyUndoReport: Equatable, Sendable {
    public var restored: [String]
    public var restoredAside: [TidyUndoRename]
    public var skipped: [TidyUndoSkip]
    public var removedEmptyFolders: [String]
    public var alreadyComplete: Bool
    /// The user chose Keep, so this journal is not undone.
    public var alreadyKept: Bool

    public static let none = TidyUndoReport(
        restored: [], restoredAside: [], skipped: [], removedEmptyFolders: [],
        alreadyComplete: false, alreadyKept: false
    )
}

/// A tidy that has not been undone and has not been kept. There is no age limit.
public struct TidyPendingJournal: Equatable, Sendable {
    public var url: URL
    public var identifier: UUID
    public var createdAt: Date
    public var root: String
}

/// Moves a confirmed plan, then can put it back. The journal is JSON lines, fsync'd before each move.
public struct TidyExecutor: Sendable {
    public let journalDirectory: URL

    public init(journalDirectory: URL) {
        self.journalDirectory = journalDirectory
    }

    /// Application Support/Nookwell/tidy-journal. Tests pass their own directory and must not call this.
    public static func defaultDirectory() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return base
            .appendingPathComponent("Nookwell", isDirectory: true)
            .appendingPathComponent("tidy-journal", isDirectory: true)
    }

    public func perform(_ plan: TidyPlan, now: Date = Date()) throws -> TidyPerformReport {
        guard plan.moves.contains(where: \.included) else {
            return TidyPerformReport(journalURL: nil, moved: [], stopped: nil)
        }
        let journal = try Journal.open(directory: journalDirectory, root: plan.root, now: now)
        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: plan.root, isDirectory: true)
        var claimed: [String: Set<String>] = [:]
        var moved: [String] = []
        var stopped: TidyFailure?

        let ordered = Self.blockersFirst(plan.moves.filter(\.included), root: plan.root)
        for item in ordered {
            guard TidyPaths.contains(item.sourcePath, in: plan.root) else {
                stopped = TidyFailure(path: item.sourcePath, message: "Outside the tidy folder")
                break
            }
            let source = URL(fileURLWithPath: item.sourcePath)
            guard fm.fileExists(atPath: source.path) else {
                stopped = TidyFailure(path: item.sourcePath, message: "No longer there")
                break
            }
            let directory: URL
            do {
                directory = try journal.ensureDirectory(root: rootURL, relative: item.destinationFolder, fileManager: fm)
            } catch {
                stopped = TidyFailure(path: item.sourcePath, message: "Could not open \(item.destinationFolder)")
                break
            }
            let directoryPath = TidyPaths.standardized(directory)
            guard TidyPaths.contains(directoryPath, in: plan.root) else {
                stopped = TidyFailure(path: item.sourcePath, message: "Destination left the tidy folder")
                break
            }
            let name = claim(item.name, in: directory, claimed: &claimed, fileManager: fm)
            let destination = directory.appendingPathComponent(name, isDirectory: item.isDirectory)
            let destinationPath = TidyPaths.standardized(destination)
            guard TidyPaths.contains(destinationPath, in: plan.root), destinationPath != item.sourcePath else {
                stopped = TidyFailure(path: item.sourcePath, message: "Refusing that destination")
                break
            }
            let size = item.isDirectory ? item.byteSize : Self.byteSize(of: source)
            do {
                try journal.append(JournalLine(
                    kind: "move", from: item.sourcePath, to: destinationPath,
                    byteSize: size, isDirectory: item.isDirectory
                ))
            } catch {
                stopped = TidyFailure(path: item.sourcePath, message: "Could not write the undo journal")
                break
            }
            do {
                try fm.moveItem(at: source, to: destination)
                moved.append(destinationPath)
            } catch {
                try? journal.append(JournalLine(kind: "cancel", from: item.sourcePath, to: destinationPath))
                stopped = TidyFailure(path: item.sourcePath, message: "Move failed")
                break
            }
        }
        if stopped == nil {
            for path in plan.removals where TidyPaths.contains(path, in: plan.root) {
                let contents = (try? fm.contentsOfDirectory(atPath: path)) ?? ["occupied"]
                guard contents.isEmpty else { continue }
                try? journal.append(JournalLine(kind: "removedDirectory", path: path))
                try? fm.removeItem(at: URL(fileURLWithPath: path, isDirectory: true))
            }
        }
        return TidyPerformReport(journalURL: journal.url, moved: moved, stopped: stopped)
    }

    /// Journals still waiting: not undone, and not marked kept. Newest first.
    public func pendingJournals() throws -> [TidyPendingJournal] {
        try Journal.list(in: journalDirectory).compactMap { url, lines in
            guard Journal.isPending(lines),
                  let header = lines.first(where: { $0.kind == "header" }),
                  let identifier = header.id,
                  let createdAt = header.createdAt,
                  let root = header.root else { return nil }
            return TidyPendingJournal(url: url, identifier: identifier, createdAt: createdAt, root: root)
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    /// Marks a journal kept. It stays on disk and is no longer offered for undo.
    @discardableResult
    public func keep(journalAt url: URL) throws -> Bool {
        try Journal.assertFile(url, in: journalDirectory)
        let lines = try Journal.read(url)
        guard Journal.isPending(lines) else { return false }
        try Journal.append(JournalLine(kind: "kept"), to: url)
        return true
    }

    /// Keeps the newest pending journal. Returns its URL, or nil when nothing is pending.
    @discardableResult
    public func keepLatest() throws -> URL? {
        guard let newest = try pendingJournals().first else { return nil }
        guard try keep(journalAt: newest.url) else { return nil }
        return newest.url
    }

    public func undoLatest() throws -> TidyUndoReport {
        guard let url = try pendingJournals().first?.url else { return .none }
        return try undo(journalAt: url)
    }

    public func undo(journalAt url: URL) throws -> TidyUndoReport {
        try Journal.assertFile(url, in: journalDirectory)
        let lines = try Journal.read(url)
        guard let header = lines.first(where: { $0.kind == "header" }), let root = header.root else {
            throw TidyError.unreadable(url.path)
        }
        if lines.contains(where: { $0.kind == "kept" }) {
            var report = TidyUndoReport.none
            report.alreadyKept = true
            return report
        }
        if lines.contains(where: { $0.kind == "complete" }) {
            var report = TidyUndoReport.none
            report.alreadyComplete = true
            return report
        }
        let fmEarly = FileManager.default
        for line in lines.reversed() where line.kind == "removedDirectory" {
            guard let path = line.path, TidyPaths.contains(path, in: root), !fmEarly.fileExists(atPath: path) else { continue }
            try? fmEarly.createDirectory(at: URL(fileURLWithPath: path, isDirectory: true), withIntermediateDirectories: true)
        }
        let cancelled = Set(lines.filter { $0.kind == "cancel" }.compactMap(\.from))
        let moves = lines.filter { $0.kind == "move" && $0.from.map { !cancelled.contains($0) } == true }
        let directories = lines.filter { $0.kind == "directory" }.compactMap(\.path)
        let fm = FileManager.default
        var report = TidyUndoReport.none
        for line in moves.reversed() {
            guard let from = line.from, let to = line.to else { continue }
            guard TidyPaths.contains(from, in: root), TidyPaths.contains(to, in: root) else {
                report.skipped.append(TidyUndoSkip(path: to, reason: .outsideRoot))
                continue
            }
            let outcome = restore(line, from: from, to: to, fileManager: fm)
            switch outcome {
            case .restored(let path):
                report.restored.append(path)
            case .aside(let note):
                report.restoredAside.append(note)
            case .skip(let reason):
                report.skipped.append(TidyUndoSkip(path: to, reason: reason))
            }
        }
        for path in directories.reversed() {
            guard TidyPaths.contains(path, in: root) else { continue }
            let name = URL(fileURLWithPath: path).lastPathComponent
            guard TidyCompartment.matchesDestination(name) else { continue }
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            let contents = (try? fm.contentsOfDirectory(atPath: path)) ?? ["occupied"]
            guard contents.isEmpty else { continue }
            do {
                try fm.removeItem(at: URL(fileURLWithPath: path, isDirectory: true))
                report.removedEmptyFolders.append(path)
            } catch {
                report.skipped.append(TidyUndoSkip(path: path, reason: .failed))
            }
        }
        try Journal.append(JournalLine(kind: "complete"), to: url)
        return report
    }

    private func claim(_ name: String, in directory: URL, claimed: inout [String: Set<String>], fileManager: FileManager) -> String {
        let key = TidyPaths.standardized(directory)
        if claimed[key] == nil {
            claimed[key] = Set((try? fileManager.contentsOfDirectory(atPath: key)) ?? [])
        }
        let chosen = TidyNames.avoidingClash(name, taken: claimed[key] ?? [])
        claimed[key, default: []].insert(chosen)
        return chosen
    }

    private static func blockersFirst(_ moves: [TidyPlannedMove], root: String) -> [TidyPlannedMove] {
        let blockers = Set(TidyCompartment.allCases.map { root + "/" + $0.rawValue })
        return moves.filter { blockers.contains($0.sourcePath) } + moves.filter { !blockers.contains($0.sourcePath) }
    }

    private static func byteSize(of url: URL) -> Int64 {
        let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        return Int64(size ?? 0)
    }

    private enum Restore {
        case restored(String)
        case aside(TidyUndoRename)
        case skip(TidyUndoSkipReason)
    }

    private func restore(_ line: JournalLine, from: String, to: String, fileManager: FileManager) -> Restore {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: to, isDirectory: &isDirectory) else { return .skip(.missing) }
        if line.isDirectory != true {
            let size = Self.byteSize(of: URL(fileURLWithPath: to))
            if let expected = line.byteSize, size != expected { return .skip(.changed) }
        }
        let originTaken = fileManager.fileExists(atPath: from)
        let destination: String
        if originTaken {
            let folder = URL(fileURLWithPath: from).deletingLastPathComponent()
            let taken = Set((try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? [])
            let name = TidyNames.avoidingClash(URL(fileURLWithPath: from).lastPathComponent, taken: taken)
            destination = TidyPaths.standardized(folder.appendingPathComponent(name))
        } else {
            destination = from
        }
        guard TidyPaths.contains(destination, in: URL(fileURLWithPath: from).deletingLastPathComponent().path)
                || destination == from else {
            return .skip(.outsideRoot)
        }
        do {
            try fileManager.moveItem(at: URL(fileURLWithPath: to), to: URL(fileURLWithPath: destination))
        } catch {
            return .skip(.failed)
        }
        if originTaken {
            return .aside(TidyUndoRename(blockedPath: from, restoredTo: destination))
        }
        return .restored(destination)
    }
}

private struct JournalLine: Codable, Equatable {
    var kind: String
    var id: UUID? = nil
    var createdAt: Date? = nil
    var root: String? = nil
    var from: String? = nil
    var to: String? = nil
    var byteSize: Int64? = nil
    var isDirectory: Bool? = nil
    var path: String? = nil
}

private struct Journal {
    let url: URL
    let root: String
    /// Seconds, no fraction, so the same stamp reads back after a relaunch.
    static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        return formatter
    }()

    static func open(directory: URL, root: String, now: Date) throws -> Journal {
        let folder = TidyPaths.standardized(directory)
        try FileManager.default.createDirectory(at: URL(fileURLWithPath: folder, isDirectory: true), withIntermediateDirectories: true)
        let url = URL(fileURLWithPath: folder).appendingPathComponent("tidy-\(UUID().uuidString).jsonl")
        try assertFile(url, in: directory)
        let header = JournalLine(kind: "header", id: UUID(), createdAt: now, root: root)
        try append(header, to: url)
        try DurableLog.syncDirectory(folder)
        return Journal(url: url, root: root)
    }

    func ensureDirectory(root rootURL: URL, relative: String, fileManager: FileManager) throws -> URL {
        var current = rootURL
        let parts = relative.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        if parts.isEmpty { return rootURL }
        for name in parts {
            guard name != ".", name != ".." else { throw TidyError.outsideRoot }
            if let existing = child(of: current, named: name, fileManager: fileManager) {
                var isDirectory: ObjCBool = false
                if fileManager.fileExists(atPath: existing.path, isDirectory: &isDirectory), isDirectory.boolValue {
                    current = existing
                    continue
                }
                throw TidyError.unreadable(existing.path)
            }
            let next = current.appendingPathComponent(name, isDirectory: true)
            let path = TidyPaths.standardized(next)
            guard TidyPaths.contains(path, in: root) else { throw TidyError.outsideRoot }
            try Self.append(JournalLine(kind: "directory", path: path), to: url)
            try fileManager.createDirectory(at: next, withIntermediateDirectories: false)
            current = next
        }
        return current
    }

    func destinationDirectory(root rootURL: URL, compartment: TidyCompartment, fileManager: FileManager) throws -> URL {
        if let existing = child(of: rootURL, named: compartment.rawValue, fileManager: fileManager) {
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: existing.path, isDirectory: &isDirectory), isDirectory.boolValue {
                return existing
            }
            throw TidyError.unreadable(existing.path)
        }
        let url = rootURL.appendingPathComponent(compartment.rawValue, isDirectory: true)
        let path = TidyPaths.standardized(url)
        guard TidyPaths.contains(path, in: root) else { throw TidyError.outsideRoot }
        if !fileManager.fileExists(atPath: path) {
            try Self.append(JournalLine(kind: "directory", path: path), to: self.url)
            try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        }
        return url
    }

    func append(_ line: JournalLine) throws {
        try Self.append(line, to: url)
    }

    static func append(_ line: JournalLine, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .formatted(Journal.stamp)
        encoder.outputFormatting = [.sortedKeys]
        var data = try encoder.encode(line)
        data.append(0x0A)
        try DurableLog.append(data, to: url.path)
    }

    static func isPending(_ lines: [JournalLine]) -> Bool {
        !lines.contains { $0.kind == "complete" || $0.kind == "kept" }
    }

    static func list(in directory: URL) throws -> [(URL, [JournalLine])] {
        let fm = FileManager.default
        let folder = TidyPaths.standardized(directory)
        guard fm.fileExists(atPath: folder) else { return [] }
        let names = try fm.contentsOfDirectory(atPath: folder)
        var found: [(URL, [JournalLine])] = []
        for name in names where name.hasPrefix("tidy-") && name.hasSuffix(".jsonl") {
            let url = URL(fileURLWithPath: folder).appendingPathComponent(name)
            found.append((url, try read(url)))
        }
        return found
    }

    static func read(_ url: URL) throws -> [JournalLine] {
        let text = try String(contentsOf: url, encoding: .utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .formatted(Journal.stamp)
        var lines: [JournalLine] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let data = Data(raw.utf8)
            lines.append(try decoder.decode(JournalLine.self, from: data))
        }
        return lines
    }

    static func assertFile(_ url: URL, in directory: URL) throws {
        let folder = TidyPaths.standardized(directory)
        let path = TidyPaths.standardized(url)
        let name = url.lastPathComponent
        guard path != folder, TidyPaths.contains(path, in: folder),
              name.hasPrefix("tidy-"), name.hasSuffix(".jsonl"), !name.contains("/") else {
            throw TidyError.journalRefused
        }
    }

    private func child(of root: URL, named name: String, fileManager: FileManager) -> URL? {
        guard let names = try? fileManager.contentsOfDirectory(atPath: root.path) else { return nil }
        guard let match = names.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return nil }
        return root.appendingPathComponent(match)
    }
}

private enum DurableLog {
    static func append(_ data: Data, to path: String) throws {
        let fd = open(path, O_WRONLY | O_CREAT | O_APPEND, mode_t(0o644))
        guard fd >= 0 else { throw TidyError.journalRefused }
        defer { _ = close(fd) }
        var pending = data
        while !pending.isEmpty {
            let wrote = pending.withUnsafeBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Int(write(fd, base, raw.count))
            }
            if wrote <= 0 { throw TidyError.journalRefused }
            pending.removeFirst(wrote)
        }
        if fsync(fd) != 0 { throw TidyError.journalRefused }
    }

    static func syncDirectory(_ path: String) throws {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { throw TidyError.journalRefused }
        defer { _ = close(fd) }
        if fsync(fd) != 0 { throw TidyError.journalRefused }
    }
}
