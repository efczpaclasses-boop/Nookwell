#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import NookwellCore
import SwiftUI

@main
struct NookwellApp: App {
    // Loaded once at launch from a small bundled JSON file. No disk scanning happens here.
    private let theme = Theme.load()

    var body: some Scene {
        Window("Nookwell", id: "main") {
            ContentView()
                .environment(\.theme, theme)
                .frame(minWidth: 900, minHeight: 580)
        }
        .defaultSize(width: 1180, height: 740)
    }
}
#else
// Lets `swift build` / `swift test` of the logic library run on non-Apple hosts.
@main
enum NookwellUnsupportedHost {
    static func main() {
        print("Nookwell needs macOS 15 or later.")
    }
}
#endif
