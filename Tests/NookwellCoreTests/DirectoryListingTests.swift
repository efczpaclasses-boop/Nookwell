import XCTest
@testable import NookwellCore

/// Listings use a directory created under the system temporary directory. Nothing here reads or removes a home folder.
final class DirectoryListingTests: XCTestCase {
    private var root: URL?

    override func tearDownWithError() throws {
        if let root {
            try Fixture.discard(root)
        }
        root = nil
    }

    func testListsATemporaryFolderAndSortsIt() throws {
        let root = try makeFixture()
        try Data("hello".utf8).write(to: root.appendingPathComponent("b.txt"))
        try Data("hey".utf8).write(to: root.appendingPathComponent("a.txt"))
        try Data("nope".utf8).write(to: root.appendingPathComponent(".hidden"))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("FolderB"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("FolderA"), withIntermediateDirectories: true)
        try Data("%PDF".utf8).write(to: root.appendingPathComponent("notes.pdf"))

        let result = LocalDirectoryReader().read(at: root)
        guard case .listing(let items, _) = result else {
            return XCTFail("Expected a listing, got \(result)")
        }
        let names = Set(items.map(\.name))
        XCTAssertEqual(names, ["b.txt", "a.txt", ".hidden", "FolderB", "FolderA", "notes.pdf"])
        XCTAssertTrue(items.first { $0.name == ".hidden" }?.isHidden == true)
        XCTAssertTrue(items.first { $0.name == "FolderA" }?.isDirectory == true)
        XCTAssertEqual(items.first { $0.name == "a.txt" }?.byteSize, 3)

        let catalog = FolderCatalog(items: items)
        XCTAssertEqual(catalog.folders.map(\.name), ["FolderA", "FolderB"])
        XCTAssertEqual(catalog.files.map(\.name), ["a.txt", "b.txt", "notes.pdf"])
        XCTAssertEqual(catalog.files.first { $0.name == "notes.pdf" }?.fileKind, .pdf)
        XCTAssertFalse(catalog.files.contains { $0.name.hasPrefix(".") })
    }

    func testMissingAndNotAFolder() throws {
        let root = try makeFixture()
        let missing = root.appendingPathComponent("no-such-folder", isDirectory: true)
        XCTAssertEqual(LocalDirectoryReader().read(at: missing), .failure(.missing))

        let file = root.appendingPathComponent("plain.txt")
        try Data("x".utf8).write(to: file)
        XCTAssertEqual(LocalDirectoryReader().read(at: file), .failure(.notAFolder))
        XCTAssertFalse(FolderProbe.isFolder(file))
        XCTAssertTrue(FolderProbe.isFolder(root))
    }

    func testPermissionDeniedIsAFriendlyFailure() throws {
        let root = try makeFixture()
        let locked = root.appendingPathComponent("locked", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: locked.appendingPathComponent("note.txt"))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        let result = LocalDirectoryReader().read(at: locked)
        XCTAssertEqual(result, .failure(.permissionDenied))
    }

    func testErrorCodesMapWithoutTouchingDisk() {
        XCTAssertEqual(
            FolderReadFailure.classify(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError)),
            .permissionDenied
        )
        XCTAssertEqual(
            FolderReadFailure.classify(NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))),
            .permissionDenied
        )
        let wrapped = NSError(
            domain: NSCocoaErrorDomain,
            code: NSFileReadUnknownError,
            userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))]
        )
        XCTAssertEqual(FolderReadFailure.classify(wrapped), .permissionDenied)
        XCTAssertEqual(
            FolderReadFailure.classify(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError)),
            .missing
        )
        XCTAssertEqual(
            FolderReadFailure.classify(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOTDIR))),
            .notAFolder
        )
    }

    func testMeasureCountsImmediateItemsAndNestedBytes() throws {
        let root = try makeFixture()
        try Data("aaaaa".utf8).write(to: root.appendingPathComponent("a.txt"))
        try Data("bbb".utf8).write(to: root.appendingPathComponent("b.txt"))
        let sub = root.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data("cccccccccc".utf8).write(to: sub.appendingPathComponent("c.txt"))
        try Data(repeating: 1, count: 100).write(to: root.appendingPathComponent(".secret"))

        let facts = FolderMeasure().inspect(root)
        XCTAssertEqual(facts.itemCount, 3)
        XCTAssertEqual(facts.totalBytes, 18)
        XCTAssertTrue(facts.sizeReady)
        XCTAssertEqual(facts.previewNames, ["a.txt", "b.txt"])
    }

    func testMeasureStopsWhenCancelledOrOverTheCap() throws {
        let root = try makeFixture()
        try Data("a".utf8).write(to: root.appendingPathComponent("a.txt"))
        try Data("b".utf8).write(to: root.appendingPathComponent("b.txt"))
        try Data("c".utf8).write(to: root.appendingPathComponent("c.txt"))

        let cancelled = FolderMeasure().inspect(root, shouldCancel: { true })
        XCTAssertEqual(cancelled.itemCount, 3)
        XCTAssertNil(cancelled.totalBytes)
        XCTAssertFalse(cancelled.sizeReady)
        XCTAssertEqual(cancelled.previewNames, ["a.txt", "b.txt", "c.txt"])

        let capped = FolderMeasure(entryCap: 1).inspect(root)
        XCTAssertEqual(capped.itemCount, 3)
        XCTAssertFalse(capped.sizeReady)
        XCTAssertNil(capped.totalBytes)
    }

    func testEmptyFolderMeasuresAsZero() throws {
        let root = try makeFixture()
        let facts = FolderMeasure().inspect(root)
        XCTAssertEqual(facts, FolderFacts(itemCount: 0, totalBytes: 0, sizeReady: true, previewNames: []))
    }

    func testUnreadableFolderMeasuresAsUnknown() throws {
        let root = try makeFixture()
        let missing = root.appendingPathComponent("gone", isDirectory: true)
        XCTAssertEqual(FolderMeasure().inspect(missing), FolderFacts.unknown)
    }

    private func makeFixture() throws -> URL {
        let root = try Fixture.make()
        self.root = root
        return root
    }
}

private enum Fixture {
    static func make() throws -> URL {
        let base = FileManager.default.temporaryDirectory.standardizedFileURL
        let root = base.appendingPathComponent("nookwell-listing-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try assertInsideTemporaryDirectory(root)
        return root
    }

    static func discard(_ url: URL) throws {
        let fm = FileManager.default
        try assertInsideTemporaryDirectory(url)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        if let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
            for child in children {
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: child.path)
            }
        }
        try fm.removeItem(at: url)
    }

    private static func assertInsideTemporaryDirectory(_ url: URL) throws {
        let base = FileManager.default.temporaryDirectory.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(base), path.contains("nookwell-listing-") else {
            XCTFail("Refusing to touch a path outside the temporary listing fixture")
            throw FixtureRefusal()
        }
    }

    private struct FixtureRefusal: Error {}
}
