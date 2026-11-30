#if canImport(SwiftUI) && canImport(AppKit)
import NookwellCore
import SwiftUI

struct FolderBrowserView: View {
    @Environment(\.theme) private var theme
    @Bindable var session: BrowserSession
    var opensOnReturn = true

    var body: some View {
        VStack(spacing: 0) {
            pathBar
            if let notice = session.notice {
                Text(notice)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color("text.secondary"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
            }
            hairline
            GeometryReader { proxy in
                folderBody(width: proxy.size.width)
            }
            hairline
            statusBar
        }
        .background(Color.clear)
        .navigationTitle(session.currentTitle)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { session.goBack() } label: { Image(systemName: "chevron.backward") }
                    .disabled(!session.canGoBack)
                    .help("Back")
                Button { session.goForward() } label: { Image(systemName: "chevron.forward") }
                    .disabled(!session.canGoForward)
                    .help("Forward")
                Button { session.goUp() } label: { Image(systemName: "chevron.up") }
                    .disabled(!session.canGoUp)
                    .help("Up")
                if session.currentURL.lastPathComponent.caseInsensitiveCompare("Downloads") == .orderedSame {
                    Button("Tidy Downloads…") { session.tidyPresented = true }
                        .help("Sort loose files in Downloads")
                }
            }
        }
        .background { returnKey }
        .sheet(isPresented: $session.goToPresented) {
            GoToFolderSheet(session: session)
        }
        .sheet(isPresented: $session.allowHelpPresented) {
            AllowAccessSheet(session: session)
        }
    }

    private var pathBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(session.crumbs.enumerated()), id: \.element.id) { index, crumb in
                        Button(crumb.title) { session.show(crumb.url) }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: index == session.crumbs.count - 1 ? .semibold : .regular))
                            .foregroundStyle(theme.color(index == session.crumbs.count - 1 ? "text.primary" : "text.secondary"))
                        if index < session.crumbs.count - 1 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(theme.color("text.tertiary"))
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            Button("⌘L") { session.goToPresented = true }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(theme.color("text.tertiary"))
                .help("Go to Folder")
        }
        .padding(.horizontal, 16)
        .frame(height: 28)
    }

    private var statusBar: some View {
        Text(session.statusText)
            .font(.system(size: 11))
            .foregroundStyle(theme.color("text.secondary"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .frame(height: 24)
    }

    private var hairline: some View {
        Rectangle()
            .fill(theme.color("stroke.hairline"))
            .frame(height: 1)
    }

    @ViewBuilder
    private func folderBody(width: CGFloat) -> some View {
        switch session.phase {
        case .loading:
            message("Opening…")
        case .failed(let failure):
            failureMessage(failure)
        case .ready where session.folders.isEmpty && session.files.isEmpty:
            message("This folder is empty.")
        case .ready:
            grid(width: width)
        }
    }

    private func grid(width: CGFloat) -> some View {
        let columns = columnCount(available: width)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !session.folders.isEmpty {
                    sectionHeader("Folders", count: session.folders.count)
                    rows(session.folders, columns: columns)
                }
                if !session.files.isEmpty {
                    sectionHeader("Files", count: session.files.count)
                    rows(session.files, columns: columns)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .focusable()
        .onKeyPress(.return) {
            session.openSelection()
            return .handled
        }
    }

    private func columnCount(available width: CGFloat) -> Int {
        let card = session.cardSize.width
        let gap: CGFloat = 16
        let usable = max(card, width - 48)
        return max(1, Int((usable + gap) / (card + gap)))
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
            Text("\(count)")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.color("text.tertiary"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 24)
        .padding(.bottom, 8)
    }

    private func rows(_ items: [CatalogItem], columns: Int) -> some View {
        let width = session.cardSize.width
        let slices = stride(from: 0, to: items.count, by: max(columns, 1)).compactMap { start -> CardRow? in
            let slice = Array(items[start..<min(start + columns, items.count)])
            guard let first = slice.first else { return nil }
            return CardRow(id: first.id, items: slice)
        }
        return ForEach(slices) { row in
            HStack(alignment: .top, spacing: 16) {
                ForEach(row.items) { item in
                    if item.isFolder {
                        FolderCard(item: item, width: width, session: session)
                            .frame(width: width)
                    } else {
                        FileCard(item: item, width: width, session: session)
                            .frame(width: width)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 16)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(theme.color("text.secondary"))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func failureMessage(_ failure: FolderReadFailure) -> some View {
        VStack(spacing: 8) {
            switch failure {
            case .permissionDenied:
                Text("No access")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.color("text.primary"))
                Text("Nookwell can't read this folder.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.color("text.secondary"))
                Button("How to allow") { session.allowHelpPresented = true }
                    .buttonStyle(.link)
            case .missing:
                Text("This folder can't be found.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.color("text.secondary"))
            case .notAFolder, .unreadable:
                Text("This folder can't be opened.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.color("text.secondary"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var returnKey: some View {
        Button("Open Selection") { session.openSelection() }
            .keyboardShortcut(.defaultAction)
            .disabled(!opensOnReturn || session.selection == nil || session.goToPresented || session.allowHelpPresented)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }
}

private struct CardRow: Identifiable {
    let id: String
    let items: [CatalogItem]
}

private struct GoToFolderSheet: View {
    @Environment(\.theme) private var theme
    @Bindable var session: BrowserSession
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Go to Folder")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
            TextField("Path or folder name", text: $session.goToText)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { session.submitGoTo() }
            if let message = session.goToMessage {
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.color("warning.ink"))
            }
            HStack {
                Spacer()
                Button("Cancel") { session.goToPresented = false }
                    .keyboardShortcut(.cancelAction)
                Button("Open") { session.submitGoTo() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
        .background(theme.color("bg.raised"))
        .onAppear { focused = true }
    }
}

private struct AllowAccessSheet: View {
    @Environment(\.theme) private var theme
    var session: BrowserSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How to allow access")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
            Text("macOS asks the first time Nookwell opens Downloads, Desktop or Documents. Choose Allow.")
                .font(.system(size: 13))
                .foregroundStyle(theme.color("text.secondary"))
                .fixedSize(horizontal: false, vertical: true)
            Text("If you chose Don't Allow, macOS remembers. You can change it in System Settings, under Privacy & Security, then Files and Folders.")
                .font(.system(size: 13))
                .foregroundStyle(theme.color("text.secondary"))
                .fixedSize(horizontal: false, vertical: true)
            Text("Nookwell will not open System Settings for you.")
                .font(.system(size: 13))
                .foregroundStyle(theme.color("text.primary"))
            HStack {
                Button("Choose a Folder…") { session.chooseFolder() }
                Spacer()
                Button("OK") { session.allowHelpPresented = false }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 8)
        }
        .padding(24)
        .frame(width: 460)
        .background(theme.color("bg.raised"))
    }
}
#endif
