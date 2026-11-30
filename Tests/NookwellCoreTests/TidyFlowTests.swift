import XCTest
@testable import NookwellCore

final class TidyFlowTests: XCTestCase {
    func testQuestionIsSkippedWhenThereAreNoUserFolders() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("notes.txt", Data("hello".utf8))
        XCTAssertFalse(TidyFlow.needsQuestion(userFolders: TidyFlow.userFolderNames(in: box.root)))
        let before = try box.signature()
        _ = try TidyPlanner(now: Date()).plan(folder: box.root)
        XCTAssertEqual(try box.signature(), before)
    }

    func testQuestionIsShownWhenTheUserHasFolders() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.nest("Invoices", file: "a.pdf", data: Data("%PDF-1.4 a".utf8))
        XCTAssertTrue(TidyFlow.needsQuestion(userFolders: TidyFlow.userFolderNames(in: box.root)))
        XCTAssertEqual(TidyFlow.userFolderNames(in: box.root), ["Invoices"])
    }

    func testKindComesFromLeadingBytes() {
        let pdf = Data("%PDF-1.4\n".utf8)
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        XCTAssertEqual(KindClassifier.kind(filename: "report.bin", header: pdf), .pdf)
        XCTAssertEqual(KindClassifier.kind(filename: "photo.txt", header: png), .image)
    }

    func testScreenshotNameNeedsADate() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("Screenshot 2026-11-30 at 10.02.11.png", Data([0x89, 0x50, 0x4E, 0x47, 1]))
        try box.write("holiday.png", Data([0x89, 0x50, 0x4E, 0x47, 2]))
        let plan = try TidyPlanner(now: Date()).plan(folder: box.root)
        let byName = Dictionary(uniqueKeysWithValues: plan.moves.map { ($0.name, $0.compartment) })
        XCTAssertEqual(byName["Screenshot 2026-11-30 at 10.02.11.png"], .screenshots)
        XCTAssertEqual(byName["holiday.png"], .images)
    }

    func testExactCopiesKeepTheOldestAndCountHashes() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        let same = Data("%PDF-1.4 same-bytes".utf8)
        let other = Data("%PDF-1.4 other-byte".utf8)
        XCTAssertEqual(same.count, other.count)
        try box.write("a.pdf", same)
        try box.write("a (1).pdf", same)
        try box.write("b.pdf", other)
        let older = Date().addingTimeInterval(-3600)
        try FileManager.default.setAttributes(
            [.creationDate: older, .modificationDate: older],
            ofItemAtPath: box.root.appendingPathComponent("a.pdf").path
        )
        let meter = TidyHashMeter()
        let plan = try TidyPlanner(now: Date(), meter: meter).plan(folder: box.root)
        let byName = Dictionary(uniqueKeysWithValues: plan.moves.map { ($0.name, $0.destinationFolder) })
        XCTAssertEqual(byName["a.pdf"], "PDFs")
        XCTAssertEqual(byName["a (1).pdf"], "Exact copies")
        XCTAssertEqual(byName["b.pdf"], "PDFs")
        XCTAssertEqual(meter.hashed, 3)
        XCTAssertEqual(TidyCompartment.duplicates.rawValue, "Exact copies")
    }

    func testProfileLearnsKeywordsOnlyFromEnoughFiles() {
        let many = (1...6).map { ProfileChild(name: "acme-invoice-\($0).pdf", modified: Date()) }
        let profile = TidyProfile.make(name: "Invoices", children: many)
        XCTAssertEqual(profile.nameWords, ["invoice"])
        XCTAssertEqual(profile.keywords, ["acme", "invoice"])
        XCTAssertEqual(profile.kindShare["PDFs"], 1)
        let few = TidyProfile.make(name: "Invoices", children: [
            ProfileChild(name: "acme-invoice-1.pdf"),
            ProfileChild(name: "acme-invoice-2.pdf")
        ])
        XCTAssertTrue(few.keywords.isEmpty)
    }

    func testMatchNeedsAClearLead() {
        let invoices = TidyProfile.make(name: "Invoices", children: (1...6).map {
            ProfileChild(name: "acme-invoice-\($0).pdf")
        })
        let work = FolderProfile(name: "Work", nameWords: ["work"], keywords: [], kindShare: ["PDFs": 1], dominantKind: "PDFs", sourceSite: nil, fileCount: 10)
        let hit = TidyMatch.score(fileName: "acme-invoice-0412.pdf", kindFolder: "PDFs", profile: invoices)
        XCTAssertEqual(hit.total, 1, accuracy: 0.001)
        XCTAssertTrue(hit.reasons.contains("name: invoice"))
        let weak = TidyMatch.score(fileName: "holiday.pdf", kindFolder: "PDFs", profile: work)
        XCTAssertEqual(weak.total, 0.40, accuracy: 0.001)
        XCTAssertNil(TidyMatch.winner(fileName: "holiday.pdf", kindFolder: "PDFs", profiles: [work]))
        let tieA = FolderProfile(name: "Alpha", nameWords: ["acme"], keywords: ["acme"], kindShare: ["PDFs": 1], dominantKind: "PDFs", sourceSite: nil, fileCount: 6)
        let tieB = FolderProfile(name: "Beta", nameWords: ["acme"], keywords: ["acme"], kindShare: ["PDFs": 1], dominantKind: "PDFs", sourceSite: nil, fileCount: 6)
        XCTAssertNil(TidyMatch.winner(fileName: "acme-note.pdf", kindFolder: "PDFs", profiles: [tieA, tieB]))
    }

    func testUnmatchedAudioUsesMusicWhenThatFolderExists() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("song.mp3", Data("ID3song".utf8))
        try box.nest("Music", file: "old.mp3", data: Data("ID3old".utf8))
        let base = try TidyPlanner(now: Date()).plan(folder: box.root)
        let profiles = TidyFlow.profiles(in: box.root)
        let plan = TidyFlow.keepFoldersPlan(base: base, profiles: profiles, userFolders: ["Music"])
        XCTAssertEqual(plan.moves.first { $0.name == "song.mp3" }?.destinationFolder, "Music")
    }

    func testLeaveHereAndRetargetStayAtTheTopLevel() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("acme-invoice-9.pdf", Data("%PDF-1.4 x".utf8))
        try box.nest("Invoices", file: "acme-invoice-1.pdf", data: Data("%PDF-1.4 a".utf8))
        try box.nest("Invoices", file: "acme-invoice-2.pdf", data: Data("%PDF-1.4 b".utf8))
        try box.nest("Invoices", file: "acme-invoice-3.pdf", data: Data("%PDF-1.4 c".utf8))
        let base = try TidyPlanner(now: Date()).plan(folder: box.root)
        var plan = TidyFlow.keepFoldersPlan(base: base, profiles: TidyFlow.profiles(in: box.root), userFolders: ["Invoices"])
        XCTAssertEqual(plan.moves.first?.destinationFolder, "Invoices")
        plan.moves[0].destinationFolder = "PDFs"
        plan.moves[0].proposedRelativePath = "PDFs/\(plan.moves[0].name)"
        XCTAssertFalse(plan.moves[0].proposedRelativePath.contains("Invoices/"))
        plan.moves[0].included = false
        let before = try box.signature()
        let performed = try TidyExecutor(journalDirectory: box.journal).perform(plan)
        XCTAssertNil(performed.journalURL)
        XCTAssertEqual(try box.signature(), before)
    }

    func testPathADoesNotChangeExistingFolders() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("notes.txt", Data("loose".utf8))
        try box.nest("Projects", file: "brief.txt", data: Data("inside".utf8))
        let before = try folderSignature(box.root.appendingPathComponent("Projects"))
        let base = try TidyPlanner(now: Date()).plan(folder: box.root)
        let plan = TidyFlow.keepFoldersPlan(base: base, profiles: TidyFlow.profiles(in: box.root), userFolders: ["Projects"])
        XCTAssertFalse(plan.moves.contains { $0.isDirectory })
        _ = try TidyExecutor(journalDirectory: box.journal).perform(plan)
        XCTAssertEqual(try folderSignature(box.root.appendingPathComponent("Projects")), before)
    }

    func testSuggestionsCoverRenameMergeAndNest() {
        let lease = (1...5).map { ProfileChild(name: "lease-\($0).pdf") }
        let untitled = TidyProfile.make(name: "untitled folder", children: lease)
        let invoices = TidyProfile.make(name: "Invoices", children: (1...4).map { ProfileChild(name: "acme-invoice-\($0).pdf") })
        let invoices2 = TidyProfile.make(name: "invoices 2", children: (1...4).map { ProfileChild(name: "acme-invoice-\($0).pdf") })
        let uni = TidyProfile.make(name: "Uni", children: [ProfileChild(name: "notes.pdf")])
        let uniNotes = TidyProfile.make(name: "Uni notes", children: [ProfileChild(name: "plan.pdf")])
        let found = TidySuggestions.propose(
            root: "/tmp/Downloads",
            profiles: [untitled, invoices, invoices2, uni, uniNotes],
            names: [:]
        )
        XCTAssertTrue(found.contains { $0.kind == .rename && $0.after == "Lease" })
        XCTAssertTrue(found.contains { $0.kind == .merge && $0.before == "invoices 2" && $0.after == "Invoices" })
        XCTAssertTrue(found.contains { $0.kind == .nest && $0.before == "Uni notes" && $0.after == "Uni" })
        XCTAssertEqual(found.filter { $0.kind == .rename || $0.kind == .merge || $0.kind == .nest }.count, 3)
    }

    func testSkippedSuggestionsStayHiddenUntilTheFolderChanges() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        let suggestion = TidySuggestion(
            id: "rename:untitled folder", kind: .rename, before: "untitled folder", after: "Lease",
            reason: "files", sourcePath: box.root.path + "/untitled folder", targetPath: nil, fingerprint: "a"
        )
        let memory = TidySkipMemory(directory: box.journal)
        XCTAssertFalse(memory.isHidden(suggestion))
        try memory.skip(suggestion)
        XCTAssertTrue(memory.isHidden(suggestion))
        var changed = suggestion
        changed.fingerprint = "b"
        XCTAssertFalse(memory.isHidden(changed))
    }

    func testMergeClashUndoesExactly() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.nest("Invoices", file: "a.pdf", data: Data("kept".utf8))
        try box.nest("invoices 2", file: "a.pdf", data: Data("moved".utf8))
        try box.nest("invoices 2", file: "b.pdf", data: Data("only".utf8))
        let before = try box.signature()
        let source = box.root.appendingPathComponent("invoices 2").path
        let plan = TidyPlan(
            root: box.root.path,
            moves: [
                TidyPlannedMove(name: "a.pdf", sourcePath: source + "/a.pdf", compartment: .pdfs, byteSize: 5, isDirectory: false, destinationFolder: "Invoices", included: true, proposedRelativePath: "Invoices/a.pdf", reason: "merge"),
                TidyPlannedMove(name: "b.pdf", sourcePath: source + "/b.pdf", compartment: .pdfs, byteSize: 4, isDirectory: false, destinationFolder: "Invoices", included: true, proposedRelativePath: "Invoices/b.pdf", reason: "merge")
            ],
            skipped: [],
            counts: [],
            removals: [source]
        )
        let executor = TidyExecutor(journalDirectory: box.journal)
        let performed = try executor.perform(plan)
        XCTAssertNil(performed.stopped)
        XCTAssertEqual(try box.hash(at: "Invoices/a.pdf"), FileDigest.hex(FileDigest.sha256(of: Data("kept".utf8))))
        XCTAssertEqual(try box.hash(at: "Invoices/a 2.pdf"), FileDigest.hex(FileDigest.sha256(of: Data("moved".utf8))))
        XCTAssertFalse(FileManager.default.fileExists(atPath: source))
        _ = try executor.undoLatest()
        XCTAssertEqual(try box.signature(), before)
    }

    func testPathBListsFolderMovesAndOneUndoRestoresThem() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("song.mp3", Data("ID3tune".utf8))
        for index in 1...4 {
            try box.nest("Invoices", file: "acme-invoice-\(index).pdf", data: Data("%PDF-1.4 \(index)".utf8))
        }
        let before = try box.signature()
        let base = try TidyPlanner(now: Date()).plan(folder: box.root)
        var plan = TidyFlow.newLayoutPlan(base: base, profiles: TidyFlow.profiles(in: box.root), root: box.root.path)
        XCTAssertTrue(plan.moves.contains { $0.isDirectory && $0.name == "Invoices" && $0.destinationFolder == "PDFs" })
        XCTAssertTrue(TidyFlow.pathsStayInside(plan))
        let folderMove = plan.moves.first { $0.name == "Invoices" }
        plan.moves = plan.moves.map { item in
            var copy = item
            if item.name == "Invoices" { copy.included = false }
            return copy
        }
        let executor = TidyExecutor(journalDirectory: box.journal)
        _ = try executor.perform(plan)
        XCTAssertTrue(FileManager.default.fileExists(atPath: box.root.appendingPathComponent("Invoices").path))
        XCTAssertEqual(folderMove?.included, true)
        plan.moves = plan.moves.map { item in
            var copy = item
            copy.included = true
            return copy
        }
        _ = try executor.undoLatest()
        let full = try executor.perform(plan)
        XCTAssertNil(full.stopped)
        XCTAssertEqual(full.moved.count, plan.moves.filter(\.included).count)
        _ = try executor.undoLatest()
        XCTAssertEqual(try box.signature(), before)
    }

    func testSecondTidyLeavesCreatedFoldersAlone() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        try box.write("notes.txt", Data("one".utf8))
        let executor = TidyExecutor(journalDirectory: box.journal)
        _ = try executor.perform(try TidyPlanner(now: Date()).plan(folder: box.root))
        try box.write("extra.txt", Data("two".utf8))
        let again = try TidyPlanner(now: Date()).plan(folder: box.root)
        XCTAssertEqual(again.moves.map(\.name), ["extra.txt"])
    }

    func testChoiceAndMotionAndScope() throws {
        let box = try TidyBox.make()
        defer { try? TidyBox.discard(box) }
        let store = TidyChoiceStore(directory: box.journal)
        XCTAssertNil(store.load())
        try store.save(.newLayout)
        XCTAssertEqual(store.load(), .newLayout)
        XCTAssertEqual(TidyMotion.previewSeconds(reduceMotion: false), 1.2)
        XCTAssertEqual(TidyMotion.previewSeconds(reduceMotion: true), 0.2)
        let plan = try TidyPlanner(now: Date()).plan(folder: box.root)
        XCTAssertTrue(TidyFlow.pathsStayInside(plan))
    }
}

private func folderSignature(_ folder: URL) throws -> [String: String] {
    guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [:] }
    var files: [String: String] = [:]
    for case let url as URL in walker {
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
        let relative = String(url.path.dropFirst(folder.path.count + 1))
        files[relative] = FileDigest.hex(try FileDigest.sha256(of: url))
    }
    return files
}
