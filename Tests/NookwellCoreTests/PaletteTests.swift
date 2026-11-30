import XCTest
@testable import NookwellCore

final class PaletteTests: XCTestCase {
    func testHexParsing() throws {
        let c = try XCTUnwrap(RGBAColor(hex: "#9ED8D0"))
        XCTAssertEqual(c.red, 0x9E / 255.0, accuracy: 1e-9)
        XCTAssertEqual(c.green, 0xD8 / 255.0, accuracy: 1e-9)
        XCTAssertEqual(c.blue, 0xD0 / 255.0, accuracy: 1e-9)
        XCTAssertEqual(c.alpha, 1)

        let withAlpha = try XCTUnwrap(RGBAColor(hex: "7CC7BE38"))
        XCTAssertEqual(withAlpha.alpha, 0x38 / 255.0, accuracy: 1e-9)

        for bad in ["", "#", "#FFF", "#GGGGGG", "#1234567", "#123456789"] {
            XCTAssertNil(RGBAColor(hex: bad), "\(bad) should not parse")
        }
    }

    func testContrastRatioBounds() throws {
        let black = try XCTUnwrap(RGBAColor(hex: "#000000"))
        let white = try XCTUnwrap(RGBAColor(hex: "#FFFFFF"))
        XCTAssertEqual(black.contrastRatio(with: white), 21, accuracy: 0.001)
        XCTAssertEqual(white.contrastRatio(with: black), 21, accuracy: 0.001)
        XCTAssertEqual(white.contrastRatio(with: white), 1, accuracy: 0.001)
    }

    func testBundledPaletteHasEveryTokenInBothAppearances() throws {
        let palette = try Palette.bundled()
        XCTAssertEqual(palette.missingTokens, [])
        XCTAssertEqual(palette["accent.fill"]?.light, RGBAColor(hex: "#9ED8D0"))
        XCTAssertEqual(palette["accent.ink"]?.dark, RGBAColor(hex: "#9BE0D7"))
    }

    func testBadHexInPaletteFileIsReported() {
        let json = ##"{"name":"x","tokens":{"bg.window":{"light":"#ZZZZZZ","dark":"#000000"}}}"##
        XCTAssertThrowsError(try Palette(jsonData: Data(json.utf8))) { error in
            XCTAssertEqual(error as? Palette.LoadError, .badHex(token: "bg.window", value: "#ZZZZZZ"))
        }
    }

    /// DESIGN.md §3: body text and every ink stay readable (WCAG AA 4.5:1) on window and card backgrounds.
    func testTextAndInkContrast() throws {
        let palette = try Palette.bundled()
        let textTokens = ["text.primary", "text.secondary", "accent.ink", "success.ink", "warning.ink",
                          "folder.plain.ink"] + FileKind.allCases.map(\.inkToken)
        for appearance in Appearance.allCases {
            for background in ["bg.window", "bg.card"] {
                let bg = try XCTUnwrap(palette[background]?.color(for: appearance))
                for token in textTokens {
                    let fg = try XCTUnwrap(palette[token]?.color(for: appearance))
                    let ratio = fg.contrastRatio(with: bg)
                    XCTAssertGreaterThanOrEqual(ratio, 4.5,
                        "\(token) on \(background) (\(appearance)) is \(ratio):1")
                }
            }
        }
    }

    /// Captions only. DESIGN.md §3: text.tertiary stays at least 4.5:1 on every window, sidebar, card, hover and raised background.
    func testTertiaryTextContrast() throws {
        let palette = try Palette.bundled()
        XCTAssertEqual(palette["text.tertiary"]?.light, RGBAColor(hex: "#6E685F"))
        XCTAssertEqual(palette["text.tertiary"]?.dark, RGBAColor(hex: "#9B958C"))
        let backgrounds = ["bg.window", "bg.sidebar", "bg.card", "bg.cardHover", "bg.raised"]
        for appearance in Appearance.allCases {
            for background in backgrounds {
                let bg = try XCTUnwrap(palette[background]?.color(for: appearance))
                let fg = try XCTUnwrap(palette["text.tertiary"]?.color(for: appearance))
                let ratio = fg.contrastRatio(with: bg)
                XCTAssertGreaterThanOrEqual(ratio, 4.5,
                    "text.tertiary on \(background) (\(appearance)) is \(ratio):1")
            }
        }
    }

    /// Kind-badge letters use accent.onFill on the kind fill (DESIGN §4, D8).
    /// Light stays at least 9.7:1 and dark at least 6.3:1. Rose quartz measures 9.75:1 and 6.32:1 with this formula, which is the §7d floor for the same pair.
    func testBadgeTextContrastOnKindFills() throws {
        let palette = try Palette.bundled()
        let lightText = try XCTUnwrap(palette["accent.onFill"]?.light)
        let darkText = try XCTUnwrap(palette["accent.onFill"]?.dark)
        for kind in FileKind.allCases {
            let fill = try XCTUnwrap(palette[kind.fillToken])
            let light = lightText.contrastRatio(with: fill.light)
            let dark = darkText.contrastRatio(with: fill.dark)
            XCTAssertGreaterThanOrEqual(light, 9.7, "\(kind) badge light is \(light):1")
            XCTAssertGreaterThanOrEqual(dark, 6.3, "\(kind) badge dark is \(dark):1")
        }
    }

    /// Labels on pastel fills use the dark text colour; glyphs use the kind ink (non-text minimum 3:1).
    func testLabelsAndGlyphsOnKindFills() throws {
        let palette = try Palette.bundled()
        let label = try XCTUnwrap(palette["text.primary"]?.light)
        for kind in FileKind.allCases {
            let fill = try XCTUnwrap(palette[kind.fillToken])
            XCTAssertGreaterThanOrEqual(label.contrastRatio(with: fill.light), 4.5, "\(kind) light fill")
            XCTAssertGreaterThanOrEqual(label.contrastRatio(with: fill.dark), 4.5, "\(kind) dark fill")
            let ink = try XCTUnwrap(palette[kind.inkToken]?.light)
            XCTAssertGreaterThanOrEqual(ink.contrastRatio(with: fill.light), 3.0, "\(kind) glyph")
        }
    }
}
