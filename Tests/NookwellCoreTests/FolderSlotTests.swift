import XCTest
@testable import NookwellCore

final class FolderSlotTests: XCTestCase {
    func testNameHashMatchesThePublishedVectors() {
        XCTAssertEqual(FolderSlots.fnv1a("uni notes"), 0x46F437E8)
        XCTAssertEqual(FolderSlots.index(forName: "Uni notes"), 0)
        XCTAssertEqual(FolderSlots.index(forName: "Receipts"), 0)
        XCTAssertEqual(FolderSlots.fnv1a("flat move"), 0x6EAF4E3B)
        XCTAssertEqual(FolderSlots.index(forName: "Flat move"), 3)
        XCTAssertEqual(FolderSlots.index(forName: "Recipes"), 4)
        XCTAssertEqual(FolderSlots.index(forName: "Wallpapers"), 6)
        XCTAssertEqual(FolderSlots.index(forName: "UNI NOTES"), 0)
        let composed = "Café"
        let decomposed = "Cafe\u{0301}"
        XCTAssertEqual(FolderSlots.index(forName: composed), 1)
        XCTAssertEqual(FolderSlots.index(forName: decomposed), FolderSlots.index(forName: composed))
    }

    func testWellKnownFoldersUseTheirSlot() {
        XCTAssertEqual(FolderSlots.token(forName: "Downloads"), "folder.tint.jade")
        XCTAssertEqual(FolderSlots.token(forName: "Desktop"), "folder.tint.aquamarine")
        XCTAssertEqual(FolderSlots.token(forName: "Documents"), "folder.tint.lapis")
        XCTAssertEqual(FolderSlots.token(forName: "Movies"), "folder.tint.ruby")
        XCTAssertEqual(FolderSlots.token(forName: "Music"), "folder.tint.citrine")
        XCTAssertEqual(FolderSlots.token(forName: "Pictures"), "folder.tint.tourmaline")
        XCTAssertEqual(FolderSlots.token(forName: "Applications"), "folder.tint.peridot")
        XCTAssertEqual(FolderSlots.token(forName: "Developer"), "folder.tint.topaz")
        XCTAssertEqual(FolderSlots.token(forName: "downloads"), FolderSlots.token(forName: "Downloads"))
    }

    func testEverySlotIsASaturatedJewel() throws {
        let palette = try Palette.bundled()
        XCTAssertEqual(FolderSlots.tokens.count, 8)
        var seen: Set<String> = []
        for token in FolderSlots.tokens {
            XCTAssertFalse(token.contains("grey") || token.contains("gray") || token.contains("neutral") || token.contains("plain"))
            let pair = try XCTUnwrap(palette[token])
            for appearance in Appearance.allCases {
                let colour = pair.color(for: appearance)
                XCTAssertGreaterThanOrEqual(colour.lchChroma, 24, "\(token) \(appearance) chroma \(colour.lchChroma)")
                let spread = max(colour.red, colour.green, colour.blue) - min(colour.red, colour.green, colour.blue)
                XCTAssertGreaterThan(spread, 0.08, "\(token) \(appearance) is too close to grey")
            }
            seen.insert(token)
        }
        XCTAssertEqual(seen.count, 8)
        for name in ["Uni notes", "Receipts", "Flat move", "Recipes", "Wallpapers", "Projects", "Holiday"] {
            XCTAssertTrue(FolderSlots.tokens.contains(FolderSlots.token(forName: name)))
        }
    }

    func testReduceTransparencyChoosesASolidFill() {
        XCTAssertEqual(GlassSurface.choice(reduceTransparency: false), .material)
        XCTAssertEqual(GlassSurface.choice(reduceTransparency: true), .solid)
    }

    func testScreenshotBadgeUsesAquamarine() {
        XCTAssertEqual(KindPaint.fillToken(filename: "Screenshot 2026-11-30 at 10.02.11.png", kind: .image), "kind.screenshot")
        XCTAssertEqual(KindPaint.fillToken(filename: "photo.png", kind: .image), "kind.image")
        XCTAssertEqual(KindPaint.fillToken(filename: "notes.pdf", kind: .pdf), "kind.pdf")
    }
}