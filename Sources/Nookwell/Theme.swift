#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import NookwellCore
import SwiftUI

/// Maps palette tokens to SwiftUI colours that follow the system light/dark appearance.
struct Theme {
    let palette: Palette?

    static func load() -> Theme {
        Theme(palette: try? Palette.bundled())
    }

    /// Unknown tokens fall back to the system label colour. There is no palette token for a missing name.
    func color(_ token: String) -> Color {
        guard let pair = palette?[token] else { return Color(nsColor: .labelColor) }
        let dynamic = NSColor(name: NSColor.Name(token)) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(pair.color(for: isDark ? .dark : .light))
        }
        return Color(nsColor: dynamic)
    }

    /// A colour for one appearance, used when a control must not follow the system (for example text on a white pill).
    func color(_ token: String, appearance: Appearance) -> Color {
        guard let pair = palette?[token] else { return Color(nsColor: .labelColor) }
        return Color(nsColor: NSColor(pair.color(for: appearance)))
    }
}

private extension NSColor {
    convenience init(_ c: RGBAColor) {
        self.init(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha)
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme(palette: nil)
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
#endif
