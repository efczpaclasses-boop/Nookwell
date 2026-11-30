import XCTest
@testable import NookwellCore

final class FolderCatalogTests: XCTestCase {
    func testFoldersFirstThenLocalizedStandardName() {
        let items = [
            item("aaa.txt", directory: false),
            item("zzz", directory: true),
            item("File 10.txt", directory: false),
            item("File 2.txt", directory: false),
            item("File 3", directory: true),
            item(".secret", directory: false, hidden: true)
        ]
        let catalog = FolderCatalog(items: items)
        XCTAssertEqual(catalog.folders.map(\.name), ["File 3", "zzz"])
        XCTAssertEqual(catalog.files.map(\.name), ["aaa.txt", "File 2.txt", "File 10.txt"])
        XCTAssertNil(catalog.folders[0].byteSize)
        XCTAssertEqual(catalog.files[0].fileKind, .document)
    }

    func testNumericOrderIsNotPlainUnicodeOrder() {
        let items = [
            item("a10.txt", directory: false),
            item("a2.txt", directory: false)
        ]
        let catalog = FolderCatalog(items: items)
        XCTAssertEqual(catalog.files.map(\.name), ["a2.txt", "a10.txt"])
        XCTAssertTrue("a10.txt" < "a2.txt", "The plain string order is the one Finder does not use")
    }

    func testHiddenItemsCanBeIncluded() {
        let items = [
            item("visible.txt", directory: false),
            item(".secret", directory: false, hidden: true)
        ]
        XCTAssertEqual(FolderCatalog(items: items).files.map(\.name), ["visible.txt"])
        XCTAssertEqual(
            Set(FolderCatalog(items: items, includeHidden: true).files.map(\.name)),
            [".secret", "visible.txt"]
        )
    }

    func testKindComesFromTheNameWhenTheTypeIsGeneric() {
        let items = [
            item("photo.jpg", directory: false, type: "public.data"),
            item("disk.dmg", directory: false, type: "public.data"),
            item("app.swift", directory: false, type: nil)
        ]
        let catalog = FolderCatalog(items: items)
        XCTAssertEqual(catalog.files.map(\.name), ["app.swift", "disk.dmg", "photo.jpg"])
        XCTAssertEqual(catalog.files.map(\.fileKind), [.code, .installer, .image])
    }

    func testByteTextAndFolderSummary() {
        XCTAssertEqual(ByteText.format(0), "0 bytes")
        XCTAssertEqual(ByteText.format(999), "999 bytes")
        XCTAssertEqual(ByteText.format(1_000), "1 KB")
        XCTAssertEqual(ByteText.format(1_500), "1.5 KB")
        XCTAssertEqual(ByteText.format(340_000), "340 KB")
        XCTAssertEqual(ByteText.format(74_000_000), "74 MB")
        XCTAssertEqual(ByteText.format(96_200_000_000), "96.2 GB")
        XCTAssertEqual(FolderText.folderSummary(count: nil, bytes: nil, sizeReady: false), "—")
        XCTAssertEqual(FolderText.folderSummary(count: 31, bytes: nil, sizeReady: false), "31 items · —")
        XCTAssertEqual(FolderText.folderSummary(count: 1, bytes: 74_000_000, sizeReady: true), "1 item · 74 MB")
        XCTAssertEqual(FolderText.folderSummary(count: 0, bytes: 0, sizeReady: true), "0 items · 0 bytes")
        XCTAssertEqual(FolderText.status(itemCount: 26, bytesAvailable: 96_200_000_000), "26 items · 96.2 GB available")
        XCTAssertEqual(FolderText.status(itemCount: 1, bytesAvailable: nil), "1 item")
        XCTAssertEqual(FolderText.badgeLetters(filename: "notes.pdf"), "PDF")
        XCTAssertEqual(FolderText.badgeLetters(filename: "photo.jpeg"), "JPE")
        XCTAssertEqual(FolderText.badgeLetters(filename: "README"), "—")
        XCTAssertEqual(FolderText.duration(48), "0:48")
        XCTAssertEqual(FolderText.duration(61), "1:01")
        XCTAssertEqual(FolderText.duration(3661), "1:01:01")
        XCTAssertEqual(FolderText.fileMeta(kind: .pdf, byteSize: 340_000, pixels: nil, duration: nil), "PDF · 340 KB")
        XCTAssertEqual(FolderText.fileMeta(kind: .image, byteSize: 10, pixels: "1920 × 1080", duration: nil), "Image · 1920 × 1080")
        XCTAssertEqual(FolderText.fileMeta(kind: .video, byteSize: 10, pixels: nil, duration: "0:48"), "Video · 0:48")
    }

    private func item(_ name: String, directory: Bool, hidden: Bool = false, type: String? = nil) -> FileSystemItem {
        FileSystemItem(name: name, isDirectory: directory, isHidden: hidden, byteSize: directory ? nil : 1, typeIdentifier: type)
    }
}
