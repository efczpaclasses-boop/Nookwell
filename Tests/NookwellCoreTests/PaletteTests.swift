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
        XCTAssertEqual(palette["accent.fill"]?.light, RGBAColor(hex: "#07705C"))
        XCTAssertEqual(palette["accent.ink"]?.dark, RGBAColor(hex: "#3FD1B0"))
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
        let textTokens = ["text.primary", "text.secondary", "accent.ink", "success.ink", "warning.ink"]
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
        XCTAssertEqual(palette["text.tertiary"]?.light, RGBAColor(hex: "#4F4A43"))
        XCTAssertEqual(palette["text.tertiary"]?.dark, RGBAColor(hex: "#B4AFA6"))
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

    /// Badge letters use each kind's `.on` colour on its fill (DESIGN §3b). Text stays at least 4.5:1.
    func testBadgeTextContrastOnKindFills() throws {
        let palette = try Palette.bundled()
        let tokens = FileKind.allCases.map { ($0.fillToken, $0.onToken) } + [("kind.screenshot", "kind.screenshot.on")]
        for (fillToken, onToken) in tokens {
            let fill = try XCTUnwrap(palette[fillToken])
            let on = try XCTUnwrap(palette[onToken])
            let light = on.light.contrastRatio(with: fill.light)
            let dark = on.dark.contrastRatio(with: fill.dark)
            XCTAssertGreaterThanOrEqual(light, 4.5, "\(onToken) on \(fillToken) light is \(light):1")
            XCTAssertGreaterThanOrEqual(dark, 4.5, "\(onToken) on \(fillToken) dark is \(dark):1")
        }
    }

    /// Text on a jewel slot uses that slot's `.on` colour.
    func testLabelsOnFolderJewels() throws {
        let palette = try Palette.bundled()
        for token in FolderSlots.tokens {
            let fill = try XCTUnwrap(palette[token])
            let on = try XCTUnwrap(palette[token + ".on"])
            XCTAssertGreaterThanOrEqual(on.light.contrastRatio(with: fill.light), 4.5, token)
            XCTAssertGreaterThanOrEqual(on.dark.contrastRatio(with: fill.dark), 4.5, token)
        }
    }
}
