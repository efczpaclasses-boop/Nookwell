#if canImport(SwiftUI) && canImport(AppKit)
import NookwellCore
import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.theme) private var theme
    @Bindable var session: BrowserSession
    var sidebar: SidebarController
    var home: HomeController

    private var showsPage: Bool { sidebar.selectedID == sidebar.editor.layout.page.id }
    private var showsHome: Bool { sidebar.selectedID == sidebar.editor.layout.home.id }

    var body: some View {
        NavigationSplitView {
            SidebarColumn(session: session, sidebar: sidebar)
                .navigationSplitViewColumnWidth(min: 180, ideal: 224, max: 300)
        } detail: {
            if showsHome {
                HomeScreen(session: session, sidebar: sidebar, home: home)
            } else if showsPage {
                EverydayPage()
            } else {
                FolderBrowserView(
                    session: session,
                    opensOnReturn: !sidebar.isEditing && sidebar.renameID == nil && !home.isEditing
                )
            }
        }
        .foregroundStyle(theme.color("text.primary"))
        .background(GlassPanel(role: .window))
        .sheet(isPresented: $session.tidyPresented) {
            TidySheet(downloads: TidySheet.downloadsFolder()) { session.tidyPresented = false }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                sidebar.saveNow()
                home.saveNow()
            }
        }
    }
}
#endif
