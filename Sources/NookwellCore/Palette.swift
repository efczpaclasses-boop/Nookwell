import Foundation

public enum Appearance: String, CaseIterable, Sendable {
    case light
    case dark
}

/// The app's colour tokens (DESIGN.md §3b, jewel glass), loaded from Palette.json.
/// Hex values live only in Palette.json, never in Swift code.
public struct Palette: Sendable {
    public struct Pair: Equatable, Sendable {
        public let light: RGBAColor
        public let dark: RGBAColor

        public func color(for appearance: Appearance) -> RGBAColor {
            appearance == .light ? light : dark
        }
    }

    public enum LoadError: Error, Equatable {
        case resourceMissing
        case badHex(token: String, value: String)
    }

    public let name: String
    public let tokens: [String: Pair]

    /// Tokens the UI relies on. A palette file missing any of these is a bug.
    public static let requiredTokens: [String] = [
        "bg.window", "bg.sidebar", "bg.card", "bg.cardHover", "bg.raised",
        "stroke.hairline", "fill.track",
        "text.primary", "text.secondary", "text.tertiary",
        "accent.fill", "accent.ink", "accent.onFill", "selection",
        "success.fill", "success.ink", "warning.ink",
        "glass.window", "glass.sidebar",
        "sheen.strong", "sheen.soft", "sheen.edge", "sheen.clear",
        "pill.fill", "pill.text",
        "kind.screenshot", "kind.screenshot.on", "kind.screenshot.ink"
    ] + FolderSlots.tokens.flatMap { [$0, $0 + ".on", $0 + ".card", $0 + ".fold"] }
        + FileKind.allCases.flatMap { [$0.fillToken, $0.onToken, $0.inkToken] }

    public init(name: String, tokens: [String: Pair]) {
        self.name = name
        self.tokens = tokens
    }

    public init(jsonData: Data) throws {
        struct RawPair: Decodable { let light: String; let dark: String }
        struct Raw: Decodable { let name: String; let tokens: [String: RawPair] }
        let raw = try JSONDecoder().decode(Raw.self, from: jsonData)
        var parsed: [String: Pair] = [:]
        for (token, pair) in raw.tokens {
            guard let light = RGBAColor(hex: pair.light) else {
                throw LoadError.badHex(token: token, value: pair.light)
            }
            guard let dark = RGBAColor(hex: pair.dark) else {
                throw LoadError.badHex(token: token, value: pair.dark)
            }
            parsed[token] = Pair(light: light, dark: dark)
        }
        self.init(name: raw.name, tokens: parsed)
    }

    /// Loads Palette.json. Inside the .app it sits in Contents/Resources;
    /// in `swift test` it comes from the package's resource bundle.
    public static func bundled() throws -> Palette {
        if let url = Bundle.main.url(forResource: "Palette", withExtension: "json") {
            return try Palette(jsonData: Data(contentsOf: url))
        }
        if let url = Bundle.module.url(forResource: "Palette", withExtension: "json") {
            return try Palette(jsonData: Data(contentsOf: url))
        }
        throw LoadError.resourceMissing
    }

    public var missingTokens: [String] {
        Self.requiredTokens.filter { tokens[$0] == nil }
    }

    public subscript(token: String) -> Pair? { tokens[token] }
}

/// File kinds that get their own colour (DESIGN.md §3).
public enum FileKind: String, CaseIterable, Sendable {
    case image, video, audio, pdf, document, archive, installer, code, other

    public var fillToken: String { "kind.\(rawValue)" }
    public var onToken: String { "kind.\(rawValue).on" }
    public var inkToken: String { "kind.\(rawValue).ink" }

    /// SF Symbol used on a card. A screenshot file is still an image here; the paint layer picks its colour.
    public var symbolName: String {
        switch self {
        case .image: return "photo"
        case .video: return "film"
        case .audio: return "waveform"
        case .pdf: return "doc.richtext"
        case .document: return "doc"
        case .archive: return "archivebox"
        case .installer: return "shippingbox"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .other: return "questionmark.square"
        }
    }

    public var label: String {
        switch self {
        case .image: return "Image"
        case .video: return "Video"
        case .audio: return "Audio"
        case .pdf: return "PDF"
        case .document: return "Document"
        case .archive: return "Archive"
        case .installer: return "Installer"
        case .code: return "Code"
        case .other: return "Other"
        }
    }
}
