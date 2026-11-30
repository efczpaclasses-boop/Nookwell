#if canImport(SwiftUI) && canImport(AppKit)
import NookwellCore
import SwiftUI

struct ContentView: View {
    @Environment(\.theme) private var theme
    var session: BrowserSession
    @State private var model = SidebarModel()

    var body: some View {
        NavigationSplitView {
            List(selection: selectionBinding) {
                ForEach(model.sections) { section in
                    if let title = section.title {
                        Section(title) { rows(section.items) }
                    } else {
                        rows(section.items)
                    }
                }
            }
            .listStyle(.sidebar)
            .tint(theme.color("accent.ink"))
            .navigationSplitViewColumnWidth(min: 180, ideal: 224, max: 300)
        } detail: {
            if model.selection == .workspaces {
                PlaceholderPage(item: .workspaces)
            } else {
                FolderBrowserView(session: session)
            }
        }
        .task(id: model.selection) {
            session.isShowingFolder = model.selection != .workspaces
            switch model.selection {
            case .home:
                session.show(KnownFolders.home())
            case .downloads:
                session.show(KnownFolders.downloads())
            case .workspaces:
                break
            }
        }
    }

    private var selectionBinding: Binding<SidebarItem?> {
        Binding(
            get: { model.selection },
            set: { newValue in if let newValue { model.select(newValue) } }
        )
    }

    @ViewBuilder
    private func rows(_ items: [SidebarItem]) -> some View {
        ForEach(items) { item in
            Label(item.title, systemImage: item.symbol)
                .tag(item)
                .contentShape(Rectangle())
                .onTapGesture { openSidebar(item) }
        }
    }

    /// Clicking Home or Downloads always opens that folder, including when the row is already selected.
    private func openSidebar(_ item: SidebarItem) {
        model.select(item)
        session.isShowingFolder = item != .workspaces
        switch item {
        case .home:
            session.show(KnownFolders.home())
        case .downloads:
            session.show(KnownFolders.downloads())
        case .workspaces:
            break
        }
    }
}

/// Stand-in page for each sidebar item. Reads nothing from disk.
struct PlaceholderPage: View {
    @Environment(\.theme) private var theme
    let item: SidebarItem

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: item.symbol)
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(theme.color("accent.ink"))
                .frame(width: 88, height: 88)
                .background(theme.color("accent.fill").opacity(0.55),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(item.title)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
            Text(item.placeholderMessage)
                .font(.system(size: 13))
                .foregroundStyle(theme.color("text.secondary"))
                .multilineTextAlignment(.center)
            KindStrip()
                .padding(.top, 8)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.color("bg.window"))
        .navigationTitle(item.title)
    }
}

/// A small row of the kind colours, so the palette is visible in this first slice.
private struct KindStrip: View {
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            ForEach(FileKind.allCases, id: \.self) { kind in
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(theme.color(kind.fillToken))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(theme.color(kind.inkToken), lineWidth: 1)
                    )
                    .frame(width: 22, height: 22)
                    .help(kind.rawValue.capitalized)
            }
        }
    }
}
#endif
