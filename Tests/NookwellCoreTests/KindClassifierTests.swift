import XCTest
@testable import NookwellCore

final class KindClassifierTests: XCTestCase {
    func testExtensionsMatchTheKindTable() {
        let cases: [(String, FileKind)] = [
            ("photo.jpg", .image),
            ("photo.HEIC", .image),
            ("clip.mov", .video),
            ("clip.MP4", .video),
            ("song.mp3", .audio),
            ("notes.pdf", .pdf),
            ("notes.PDF", .pdf),
            ("letter.txt", .document),
            ("sheet.xlsx", .document),
            ("slides.pptx", .document),
            ("essay.docx", .document),
            ("bundle.zip", .archive),
            ("files.tar.gz", .archive),
            ("disk.dmg", .installer),
            ("setup.pkg", .installer),
            ("setup.mpkg", .installer),
            ("main.swift", .code),
            ("data.json", .code),
            ("config.yaml", .code),
            ("config.yml", .code),
            ("readme.md", .code),
            ("readme.markdown", .code),
            ("mystery.qqqzzz", .other),
            ("README", .other)
        ]
        for (name, kind) in cases {
            XCTAssertEqual(KindClassifier.kind(filename: name), kind, name)
        }
    }

    func testInstallerWinsOverArchiveAndGenericData() {
        XCTAssertEqual(KindClassifier.kind(filename: "disk.dmg", typeIdentifier: "public.data"), .installer)
        XCTAssertEqual(KindClassifier.kind(filename: "disk.dmg", typeIdentifier: "public.archive"), .installer)
    }

    func testGenericTypeFallsBackToTheExtension() {
        XCTAssertEqual(KindClassifier.kind(filename: "notes.pdf", typeIdentifier: "public.data"), .pdf)
        XCTAssertEqual(KindClassifier.kind(filename: "data.json", typeIdentifier: "public.data"), .code)
        XCTAssertEqual(KindClassifier.kind(filename: "readme.md", typeIdentifier: "public.symlink"), .code)
    }

    func testCodeComesBeforePlainText() {
        XCTAssertEqual(KindClassifier.kind(filename: "data.json", typeIdentifier: "public.text"), .code)
        XCTAssertEqual(KindClassifier.kind(filename: "readme.md", typeIdentifier: "public.text"), .code)
        XCTAssertEqual(KindClassifier.kind(filename: "letter.txt", typeIdentifier: "public.text"), .document)
    }

    func testEveryKindHasASymbolAndLabel() {
        var symbols: [String] = []
        for kind in FileKind.allCases {
            XCTAssertFalse(kind.symbolName.isEmpty)
            XCTAssertFalse(kind.label.isEmpty)
            symbols.append(kind.symbolName)
        }
        XCTAssertEqual(Set(symbols).count, symbols.count)
    }

    #if canImport(UniformTypeIdentifiers)
    func testSpecificTypeIdentifier() {
        XCTAssertEqual(KindClassifier.kind(filename: "file.bin", typeIdentifier: "public.image"), .image)
        XCTAssertEqual(KindClassifier.kind(filename: "file.bin", typeIdentifier: "public.jpeg"), .image)
        XCTAssertEqual(KindClassifier.kind(filename: "file.bin", typeIdentifier: "public.movie"), .video)
        XCTAssertEqual(KindClassifier.kind(filename: "file.bin", typeIdentifier: "public.audio"), .audio)
        XCTAssertEqual(KindClassifier.kind(filename: "file.bin", typeIdentifier: "com.adobe.pdf"), .pdf)
        XCTAssertEqual(KindClassifier.kind(filename: "file.bin", typeIdentifier: "public.json"), .code)
        XCTAssertEqual(KindClassifier.kind(filename: "main.swift", typeIdentifier: "public.swift-source"), .code)
        XCTAssertEqual(KindClassifier.kind(filename: "file.bin", typeIdentifier: "com.apple.disk-image"), .installer)
        XCTAssertEqual(KindClassifier.kind(filename: "file.bin", typeIdentifier: "public.zip"), .archive)
    }
    #endif
}
