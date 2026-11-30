#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import NookwellCore
import SwiftUI

@main
struct NookwellApp: App {
    // Loaded once at launch from a small bundled JSON file. No disk scanning happens here.
    private let theme = Theme.load()
    @State private var session = BrowserSession()
    @State private var sidebar = SidebarController()
    @State private var home = HomeController()

    var body: some Scene {
        Window("Nookwell", id: "main") {
            ContentView(session: session, sidebar: sidebar, home: home)
                .environment(\.theme, theme)
                .frame(minWidth: 900, minHeight: 580)
        }
        .defaultSize(width: 1180, height: 740)
        .commands {
            CommandMenu("Folder") {
                Button("Tidy Downloads…") { session.tidyPresented = true }
            }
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
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") {
                    if home.editor.canUndo { home.undo() } else { sidebar.undo() }
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!home.editor.canUndo && !sidebar.editor.canUndo)
                Button("Redo") {
                    if home.editor.canRedo { home.redo() } else { sidebar.redo() }
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!home.editor.canRedo && !sidebar.editor.canRedo)
            }
            CommandGroup(after: .sidebar) {
                Button(sidebar.isEditing ? "Done" : "Customise Sidebar…") { sidebar.toggleEditing() }
                Button("Sidebar Templates…") { sidebar.showTemplates = true }
                Button("Reset Sidebar to Default…") { sidebar.showResetConfirm = true }
                Divider()
                Button("Move Up") { sidebar.moveSelection(direction: -1) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    .disabled(!sidebar.isEditing)
                Button("Move Down") { sidebar.moveSelection(direction: 1) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                    .disabled(!sidebar.isEditing)
                Button("Move Widget Left") { home.moveSelection(direction: -1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    .disabled(!home.isEditing || home.selectedID == nil)
                Button("Move Widget Right") { home.moveSelection(direction: 1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    .disabled(!home.isEditing || home.selectedID == nil)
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
