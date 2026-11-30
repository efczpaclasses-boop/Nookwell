#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import NookwellCore
import SwiftUI

@main
struct NookwellApp: App {
    // Loaded once at launch from a small bundled JSON file. No disk scanning happens here.
    private let theme = Theme.load()
    @State private var session = BrowserSession()

    var body: some Scene {
        Window("Nookwell", id: "main") {
            ContentView(session: session)
                .environment(\.theme, theme)
                .frame(minWidth: 900, minHeight: 580)
        }
        .defaultSize(width: 1180, height: 740)
        .commands {
            CommandMenu("Go") {
                Button("Back") { session.goBack() }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(!session.canGoBack)
                Button("Forward") { session.goForward() }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(!session.canGoForward)
                Button("Up") { session.goUp() }
                    .keyboardShortcut(.upArrow, modifiers: .command)
                    .disabled(!session.canGoUp)
                Divider()
                Button("Go to Folder…") { session.goToPresented = true }
                    .keyboardShortcut("l", modifiers: .command)
                    .disabled(!session.isShowingFolder)
            }
            CommandGroup(after: .toolbar) {
                Button("Smaller Cards") { session.shrinkCards() }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(session.cardSize == .small || !session.isShowingFolder)
                Button("Bigger Cards") { session.growCards() }
                    .keyboardShortcut("+", modifiers: .command)
                    .disabled(session.cardSize == .large || !session.isShowingFolder)
            }
        }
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
