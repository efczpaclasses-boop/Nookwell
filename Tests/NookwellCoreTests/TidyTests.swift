import XCTest
@testable import NookwellCore

final class TidyTests: XCTestCase {
    func testStreamingHashMatchesKnownDigests() {
        XCTAssertEqual(FileDigest.hex(FileDigest.sha256(of: Data())),
                       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(FileDigest.hex(FileDigest.sha256(of: Data("abc".utf8))),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testHeaderBeatsTheExtensionAndZipKeepsADocumentExtension() {
        let pdf = Data("%PDF-1.4\n".utf8)
        XCTAssertEqual(KindClassifier.kind(filename: "notes.txt", header: pdf), .pdf)
        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        png.append(Data(repeating: 0, count: 8))
        XCTAssertEqual(KindClassifier.kind(filename: "picture.bin", header: png), .image)
        let zip = Data([0x50, 0x4B, 0x03, 0x04]) + Data(repeating: 0, count: 8)
        XCTAssertEqual(KindClassifier.kind(filename: "essay.docx", header: zip), .document)
        XCTAssertEqual(KindClassifier.kind(filename: "bundle.zip", header: zip), .archive)
        XCTAssertEqual(KindClassifier.kind(filename: "disk.dmg", header: pdf), .installer)
    }

    func testClashNamesPutTheNumberBeforeTheExtension() {
        XCTAssertEqual(TidyNames.numbered("a.pdf", 2), "a 2.pdf")
        XCTAssertEqual(TidyNames.numbered("Projects", 3), "Projects 3")
        XCTAssertEqual(TidyNames.avoidingClash("a.pdf", taken: ["a.pdf", "A 2.PDF"]), "a 3.pdf")
    }

    func testPlanReadsWithoutChangingTheTree() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("notes.txt", Data("hello".utf8))
        try box.write("photo.png", png)
        try box.write("Screenshot 2026-11-30 at 10.00.00.png", png + Data([9]))
        try box.nest("Projects", file: "brief.txt", data: Data("stay".utf8))
        let before = try box.signature()
        let plan = try TidyPlanner(now: Date()).plan(folder: box.root)
        XCTAssertEqual(try box.signature(), before)
        XCTAssertEqual(try box.fileCount(), try fileCount(box.root))
        let compartments = Dictionary(uniqueKeysWithValues: plan.moves.map { ($0.name, $0.compartment) })
        XCTAssertEqual(compartments["notes.txt"], .documents)
        XCTAssertEqual(compartments["photo.png"], .images)
        XCTAssertEqual(compartments["Screenshot 2026-11-30 at 10.00.00.png"], .screenshots)
        XCTAssertNil(compartments["Projects"])
        XCTAssertEqual(
            plan.skipped.first { $0.name == "Projects" }?.reason,
            .existingFolder
        )
        XCTAssertEqual(plan.skipped.first { $0.name == "Projects" }?.reason.rawValue, "existing folder, left in place")
        XCTAssertFalse(plan.moves.contains { $0.isDirectory })
        XCTAssertEqual(plan.counts.first { $0.compartment == .images }?.count, 1)
        XCTAssertGreaterThan(plan.counts.first { $0.compartment == .images }?.totalBytes ?? 0, 0)
    }

    func testPlanSkipsHiddenPartialAndFreshFilesAndDestinationFolders() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("keep.pdf", Data("%PDF-1.4 keep".utf8))
        try box.write(".secret.pdf", Data("%PDF-1.4 hidden".utf8))
        try box.write("video.crdownload", Data("partial".utf8))
        try box.write("page.download", Data("partial".utf8))
        try box.write("movie.part", Data("partial".utf8))
        try box.write("song.partial", Data("partial".utf8))
        try box.nest("track.mp3.download", file: "chunk", data: Data("x".utf8))
        try box.write("fresh.txt", Data("now".utf8), age: 5)
        try box.makeFolder("Images")
        try box.write("Images/already.png", png, age: 120)
        let plan = try TidyPlanner(now: Date()).plan(folder: box.root)
        let moved = Set(plan.moves.map(\.name))
        XCTAssertEqual(moved, ["keep.pdf"])
        XCTAssertTrue(plan.skipped.contains { $0.name == ".secret.pdf" && $0.reason == .hidden })
        XCTAssertTrue(plan.skipped.contains { $0.name == "video.crdownload" && $0.reason == .partialDownload })
        XCTAssertTrue(plan.skipped.contains { $0.name == "page.download" && $0.reason == .partialDownload })
        XCTAssertTrue(plan.skipped.contains { $0.name == "movie.part" && $0.reason == .partialDownload })
        XCTAssertTrue(plan.skipped.contains { $0.name == "song.partial" && $0.reason == .partialDownload })
        XCTAssertTrue(plan.skipped.contains { $0.name == "track.mp3.download" && $0.reason == .partialDownload })
        XCTAssertTrue(plan.skipped.contains { $0.name == "fresh.txt" && $0.reason == .stillChanging })
        XCTAssertTrue(plan.skipped.contains { $0.name == "Images" && $0.reason == .existingFolder })
        XCTAssertFalse(plan.moves.contains { $0.sourcePath.contains("/Images/") })
    }

    func testDuplicatesFollowBytesNotNames() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        let same = Data("%PDF-1.4 same-bytes".utf8)
        try box.write("a.pdf", same)
        try box.write("copy.pdf", same)
        try box.write("other.pdf", Data("%PDF-1.4 different!!".utf8))
        let plan = try TidyPlanner(now: Date()).plan(folder: box.root)
        let byName = Dictionary(uniqueKeysWithValues: plan.moves.map { ($0.name, $0.compartment) })
        XCTAssertEqual(byName["a.pdf"], .pdfs)
        XCTAssertEqual(byName["copy.pdf"], .duplicates)
        XCTAssertEqual(byName["other.pdf"], .pdfs)
        XCTAssertEqual(plan.counts.first { $0.compartment == .duplicates }?.count, 1)
    }

    func testExecuteThenUndoRestoresPathsAndHashes() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("notes.txt", Data("alpha".utf8))
        try box.write("photo.png", png)
        try box.write("Screenshot 2026.png", png)
        try box.write("song.txt", Data("not-audio".utf8))
        try box.nest("Projects", file: "brief.txt", data: Data("inside".utf8))
        try box.write(".keep", Data("hidden".utf8))
        try box.write("x.crdownload", Data("busy".utf8))
        let same = Data("duplicate-body".utf8)
        try box.write("one.bin", same)
        try box.write("two.bin", same)
        let before = try box.signature()
        let beforeCount = try box.fileCount()
        let plan = try TidyPlanner(now: Date()).plan(folder: box.root)
        let executor = TidyExecutor(journalDirectory: box.journal)
        let performed = try executor.perform(plan)
        XCTAssertNil(performed.stopped)
        XCTAssertTrue(FileManager.default.fileExists(atPath: box.root.appendingPathComponent("Projects/brief.txt").path))
        XCTAssertFalse(plan.moves.contains { $0.name == "Projects" })
        XCTAssertEqual(try box.fileCount(), beforeCount)
        XCTAssertFalse(try box.signature() == before)
        let again = try TidyPlanner(now: Date()).plan(folder: box.root)
        XCTAssertTrue(again.moves.isEmpty, "A second plan is a no-op")
        let second = try executor.perform(again)
        XCTAssertNil(second.journalURL)
        XCTAssertEqual(try box.fileCount(), beforeCount)
        let undone = try executor.undoLatest()
        XCTAssertTrue(undone.skipped.isEmpty)
        XCTAssertTrue(undone.restoredAside.isEmpty)
        XCTAssertEqual(try box.signature(), before)
        XCTAssertEqual(try box.fileCount(), beforeCount)
        let replay = try executor.undoLatest()
        XCTAssertTrue(replay.alreadyComplete || replay.restored.isEmpty)
    }

    func testUndoAfterAFreshExecutorReadsTheJournal() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("letter.txt", Data("dear".utf8))
        try box.nest("Holiday", file: "pic.png", data: png)
        let before = try box.signature()
        let plan = try TidyPlanner(now: Date()).plan(folder: box.root)
        let first = TidyExecutor(journalDirectory: box.journal)
        _ = try first.perform(plan)
        let second = TidyExecutor(journalDirectory: box.journal)
        let undone = try second.undoLatest()
        XCTAssertFalse(undone.alreadyComplete)
        XCTAssertFalse(undone.alreadyKept)
        XCTAssertEqual(try box.signature(), before)
    }

    func testNoOverwriteAndUndoWhenTheOriginalIsTaken() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.makeFolder("PDFs")
        try box.write("PDFs/a.pdf", Data("%PDF-1.4 old".utf8))
        try box.write("a.pdf", Data("%PDF-1.4 new".utf8))
        let oldHash = FileDigest.hex(FileDigest.sha256(of: Data("%PDF-1.4 old".utf8)))
        let newHash = FileDigest.hex(FileDigest.sha256(of: Data("%PDF-1.4 new".utf8)))
        let beforeCount = try box.fileCount()
        let plan = try TidyPlanner(now: Date()).plan(folder: box.root)
        XCTAssertEqual(plan.moves.map(\.name), ["a.pdf"])
        let executor = TidyExecutor(journalDirectory: box.journal)
        let performed = try executor.perform(plan)
        XCTAssertNil(performed.stopped)
        XCTAssertEqual(try box.hash(at: "PDFs/a.pdf"), oldHash)
        XCTAssertEqual(try box.hash(at: "PDFs/a 2.pdf"), newHash)
        XCTAssertEqual(try box.fileCount(), beforeCount)
        try box.write("a.pdf", Data("blocker".utf8), age: 0)
        let undone = try executor.undoLatest()
        XCTAssertEqual(undone.restoredAside.count, 1)
        XCTAssertEqual(try box.hash(at: "a.pdf"), FileDigest.hex(FileDigest.sha256(of: Data("blocker".utf8))))
        XCTAssertEqual(try box.hash(at: "a 2.pdf"), newHash)
        XCTAssertEqual(try box.hash(at: "PDFs/a.pdf"), oldHash)
        XCTAssertEqual(try box.fileCount(), beforeCount + 1)
    }

    func testAnOldJournalCanStillBeUndone() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("letter.txt", Data("dear".utf8))
        let before = try box.signature()
        let plan = try TidyPlanner(now: Date()).plan(folder: box.root)
        let executor = TidyExecutor(journalDirectory: box.journal)
        let performed = try executor.perform(plan, now: Date().addingTimeInterval(-800 * 24 * 60 * 60))
        let pending = try executor.pendingJournals()
        XCTAssertEqual(pending.map(\.url), [try XCTUnwrap(performed.journalURL)])
        let undone = try executor.undo(journalAt: try XCTUnwrap(performed.journalURL))
        XCTAssertFalse(undone.alreadyKept)
        XCTAssertFalse(undone.restored.isEmpty)
        XCTAssertEqual(try box.signature(), before)
    }

    func testAKeptJournalIsNotListedOrUndone() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("letter.txt", Data("dear".utf8))
        try box.nest("Notes", file: "a.txt", data: Data("leave".utf8))
        let plan = try TidyPlanner(now: Date()).plan(folder: box.root)
        XCTAssertFalse(plan.moves.contains { $0.isDirectory || $0.name == "Notes" })
        XCTAssertEqual(plan.skipped.first { $0.name == "Notes" }?.reason.rawValue, "existing folder, left in place")
        let executor = TidyExecutor(journalDirectory: box.journal)
        let performed = try executor.perform(plan)
        let tidy = try box.signature()
        XCTAssertTrue(FileManager.default.fileExists(atPath: box.root.appendingPathComponent("Notes/a.txt").path))
        XCTAssertEqual(try executor.pendingJournals().count, 1)
        let kept = try executor.keepLatest()
        XCTAssertEqual(kept, performed.journalURL)
        XCTAssertTrue(try executor.pendingJournals().isEmpty)
        let undone = try executor.undo(journalAt: try XCTUnwrap(performed.journalURL))
        XCTAssertTrue(undone.alreadyKept)
        XCTAssertTrue(undone.restored.isEmpty)
        XCTAssertEqual(try executor.undoLatest().restored, [])
        XCTAssertEqual(try box.signature(), tidy)
        XCTAssertFalse(try executor.keep(journalAt: try XCTUnwrap(performed.journalURL)))
    }

    func testAFailedMoveStopsAndDoesNotDropFiles() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("a.txt", Data("aaa".utf8))
        try box.write("b.txt", Data("bbb".utf8))
        let beforeCount = try box.fileCount()
        let plan = try TidyPlanner(now: Date()).plan(folder: box.root)
        try FileManager.default.removeItem(at: box.root.appendingPathComponent("b.txt"))
        let executor = TidyExecutor(journalDirectory: box.journal)
        let performed = try executor.perform(plan)
        XCTAssertNotNil(performed.stopped)
        XCTAssertEqual(try box.fileCount(), beforeCount - 1)
        _ = try executor.undoLatest()
        XCTAssertEqual(try box.fileCount(), beforeCount - 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: box.root.appendingPathComponent("a.txt").path))
    }
}

private let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 1, count: 16)

private func fileCount(_ root: URL) throws -> Int {
    let fm = FileManager.default
    guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return 0 }
    var count = 0
    for case let url as URL in walker {
        if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true { count += 1 }
    }
    return count
}

private struct TidyBox {
    var root: URL
    var journal: URL

    static func make() throws -> TidyBox {
        let base = FileManager.default.temporaryDirectory.standardizedFileURL
        let id = UUID().uuidString
        let root = base.appendingPathComponent("nookwell-tidy-\(id)", isDirectory: true)
        let journal = base.appendingPathComponent("nookwell-tidy-journal-\(id)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: journal, withIntermediateDirectories: true)
        try assertOwn(root)
        try assertOwn(journal)
        return TidyBox(root: root, journal: journal)
    }

    static func discard(_ box: TidyBox) throws {
        try assertOwn(box.root)
        try assertOwn(box.journal)
        let fm = FileManager.default
        try? fm.removeItem(at: box.root)
        try? fm.removeItem(at: box.journal)
    }

    func write(_ relative: String, _ data: Data, age: TimeInterval = 120) throws {
        let url = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-age)],
            ofItemAtPath: url.path
        )
    }

    func nest(_ folder: String, file: String, data: Data) throws {
        try write("\(folder)/\(file)", data)
    }

    func makeFolder(_ name: String) throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent(name, isDirectory: true), withIntermediateDirectories: true)
    }

    func signature() throws -> [String: String] {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return [:] }
        var files: [String: String] = [:]
        for case let url as URL in walker {
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            let relative = String(url.path.dropFirst(root.path.count + 1))
            files[relative] = FileDigest.hex(try FileDigest.sha256(of: url))
        }
        return files
    }

    func fileCount() throws -> Int { try NookwellCoreTests_fileCount(root) }

    func hash(at relative: String) throws -> String {
        try FileDigest.hex(FileDigest.sha256(of: root.appendingPathComponent(relative)))
    }

    private static func assertOwn(_ url: URL) throws {
        let base = FileManager.default.temporaryDirectory.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(base), path.contains("nookwell-tidy-") else {
            XCTFail("Refusing to touch a path outside the temporary tidy fixture")
            throw TidyBoxRefusal()
        }
    }
}

private func NookwellCoreTests_fileCount(_ root: URL) throws -> Int {
    try fileCount(root)
}

private struct TidyBoxRefusal: Error {}
