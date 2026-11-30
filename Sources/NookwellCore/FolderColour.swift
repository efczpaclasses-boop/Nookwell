import Foundation

/// Eight jewel slots for folders. No grey slot, and no way to ask for one.
public enum FolderSlots {
    public static let tokens: [String] = [
        "folder.tint.jade",
        "folder.tint.aquamarine",
        "folder.tint.lapis",
        "folder.tint.ruby",
        "folder.tint.citrine",
        "folder.tint.tourmaline",
        "folder.tint.peridot",
        "folder.tint.topaz"
    ]

    /// Well-known home folders, then FNV-1a of the canonical lowercased name, mod 8.
    public static func index(forName name: String) -> Int {
        let key = canonical(name)
        if let known = wellKnown[key] { return known }
        return Int(fnv1a(key) % UInt32(tokens.count))
    }

    public static func token(forName name: String) -> String { tokens[index(forName: name)] }
    public static func onToken(forName name: String) -> String { token(forName: name) + ".on" }
    public static func cardToken(forName name: String) -> String { token(forName: name) + ".card" }
    public static func foldToken(forName name: String) -> String { token(forName: name) + ".fold" }

    public static func isWellKnown(_ name: String) -> Bool {
        wellKnown[canonical(name)] != nil
    }

    /// Home chips, in the order on the Home screen. Fill is the 94% jewel.
    public static func chip(_ title: String) -> (fill: String, on: String) {
        let token: String
        switch title {
        case "This week": token = tokens[0]
        case "Screenshots": token = tokens[5]
        case "Over 100 MB": token = tokens[7]
        case "PDFs": token = tokens[3]
        default: token = tokens[0]
        }
        return (token + ".card", token + ".on")
    }

    /// Widget cards. Pinned uses that folder's own slot.
    public static func surface(for kind: HomeWidgetKind, pinnedName: String?) -> (fill: String, on: String) {
        let token: String
        switch kind {
        case .storage: token = tokens[2]
        case .downloads: token = tokens[0]
        case .pinned: token = pinnedName.map(token(forName:)) ?? tokens[0]
        case .recent: token = tokens[1]
        case .clock: token = tokens[4]
        case .workspaces: token = tokens[5]
        }
        return (token + ".card", token + ".on")
    }

    private static func canonical(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    /// Offset basis 0x811C9DC5, prime 0x01000193, over UTF-8 bytes.
    static func fnv1a(_ text: String) -> UInt32 {
        var hash: UInt32 = 0x811C9DC5
        for byte in text.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 0x01000193
        }
        return hash
    }

    private static let wellKnown: [String: Int] = [
        "desktop": 1,
        "documents": 2,
        "downloads": 0,
        "pictures": 5,
        "movies": 3,
        "music": 4,
        "applications": 6,
        "developer": 7,
        "public": 4,
        "library": 2,
        "icloud drive": 1
    ]
}

/// Which colour a file badge uses. Screenshots are images to the classifier and aquamarine here.
public enum KindPaint {
    public static func fillToken(filename: String, kind: FileKind) -> String {
        screenshot(filename, kind: kind) ? "kind.screenshot" : kind.fillToken
    }

    public static func onToken(filename: String, kind: FileKind) -> String {
        screenshot(filename, kind: kind) ? "kind.screenshot.on" : kind.onToken
    }

    public static func inkToken(filename: String, kind: FileKind) -> String {
        screenshot(filename, kind: kind) ? "kind.screenshot.ink" : kind.inkToken
    }

    private static func screenshot(_ filename: String, kind: FileKind) -> Bool {
        guard kind == .image else { return false }
        let base = (filename as NSString).deletingPathExtension
        let folded = base.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
        return folded.hasPrefix("screenshot") || folded.hasPrefix("screen shot") || folded.hasPrefix("screen recording")
    }
}

/// Window and sidebar only. Tiles, widgets and cards stay flat so a window never has more than two blurs.
public enum GlassSurface: Equatable, Sendable {
    case material
    case solid

    public static func choice(reduceTransparency: Bool) -> GlassSurface {
        reduceTransparency ? .solid : .material
    }
}
