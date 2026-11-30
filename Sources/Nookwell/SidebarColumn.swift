#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import NookwellCore
import SwiftUI
import UniformTypeIdentifiers

struct SidebarColumn: View {
    @Environment(\.theme) private var theme
    var session: BrowserSession
    @Bindable var sidebar: SidebarController
    @FocusState private var focusedRename: UUID?

    var body: some View {
        VStack(spacing: 0) {
            if sidebar.isEditing { editBar }
            if let banner = sidebar.banner { bannerBar(banner) }
            if let message = sidebar.loadMessage { messageBar(message) }
            findField
            switcher
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    row(shortcut: sidebar.editor.layout.home, section: nil)
                    row(shortcut: sidebar.editor.layout.page, section: nil)
                    ForEach(sidebar.editor.layout.sections) { section in
                        sectionBlock(section)
                    }
                    if sidebar.isEditing { editFooter }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
            footer
        }
        .background(GlassPanel(role: .sidebar))
        .focusable()
        .onChange(of: sidebar.renameID) { _, id in focusedRename = id }
        .onKeyPress(.escape) {
            if sidebar.renameID != nil {
                sidebar.cancelRename()
                return .handled
            }
            if sidebar.isEditing {
                sidebar.isEditing = false
                return .handled
            }
            return .ignored
        }
        .background { editEscape }
        .onKeyPress(.return) {
            guard sidebar.isEditing, sidebar.renameID == nil, let id = sidebar.selectedID else { return .ignored }
            sidebar.beginRename(id: id, text: label(for: id))
            return .handled
        }
        .contextMenu {
            Button(sidebar.isEditing ? "Done" : "Customise Sidebar…") { sidebar.toggleEditing() }
        }
        .task { await watchVolumes() }
        .sheet(isPresented: $sidebar.showTemplates) {
            TemplatePickerSheet(sidebar: sidebar)
        }
        .confirmationDialog("Reset the sidebar to the default layout?", isPresented: $sidebar.showResetConfirm, titleVisibility: .visible) {
            Button("Reset Sidebar") { sidebar.resetToDefault() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your pinned shortcuts are forgotten. Nothing on disk is changed.")
        }
        .confirmationDialog("This shortcut isn't available.", isPresented: unavailablePresented, titleVisibility: .visible) {
            Button("Locate…") { sidebar.locatePending() }
            Button("Remove Shortcut") { sidebar.removePending() }
            Button("Cancel", role: .cancel) { sidebar.pendingUnavailable = nil }
        } message: {
            Text("The folder or file may have moved. Locating it only updates the shortcut.")
        }
    }

    private var editEscape: some View {
        Button("Leave Customise") {
            if sidebar.renameID != nil { sidebar.cancelRename() }
            else { sidebar.isEditing = false }
        }
        .keyboardShortcut(.cancelAction)
        .disabled(!sidebar.isEditing || sidebar.showTemplates || sidebar.showResetConfirm || sidebar.pendingUnavailable != nil)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private var unavailablePresented: Binding<Bool> {
        Binding(
            get: { sidebar.pendingUnavailable != nil },
            set: { if !$0 { sidebar.pendingUnavailable = nil } }
        )
    }

    private var editBar: some View {
        HStack {
            Text("Customise sidebar")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.color("text.tertiary"))
                .textCase(nil)
            Spacer()
            Button("Done") { sidebar.toggleEditing() }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.color("accent.ink"))
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
    }

    private func bannerBar(_ text: String) -> some View {
        HStack {
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
                .lineLimit(2)
            Spacer()
            Button("Undo") { sidebar.undo() }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.color("accent.ink"))
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
    }

    private func messageBar(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(theme.color("text.secondary"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
    }

    private var findField: some View {
        HStack {
            Text("Find…")
                .foregroundStyle(theme.color("text.tertiary"))
            Spacer()
            Text("⌘K")
                .foregroundStyle(theme.color("text.tertiary"))
        }
        .font(.system(size: 13))
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(theme.color("fill.track"), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .help("Find comes in a later version")
        .accessibilityLabel("Find, not in this version")
    }

    private var switcher: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(theme.color("accent.fill"))
                .frame(width: 12, height: 12)
            Text("Everyday")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
            Spacer()
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(theme.color("fill.track"), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .help("Switching workspaces comes in a later version")
    }

    private func sectionBlock(_ section: SidebarSection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(section)
            switch section.kind {
            case .custom:
                ForEach(section.items) { item in
                    row(shortcut: item, section: section.id)
                }
                if sidebar.isEditing { addFolderRow(section) }
            case .locations:
                ForEach(section.visibleVolumes(sidebar.volumes)) { volume in
                    volumeRow(volume, section: section.id)
                }
            case .layouts, .tags, .smart:
                if let note = section.note {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.color("text.tertiary"))
                        .padding(.leading, sidebar.isEditing ? 28 : 28)
                        .padding(.bottom, 4)
                }
            }
        }
        .onDrop(of: [.fileURL, .plainText], isTargeted: nil) { providers in
            sidebar.handleDrop(providers, section: section.id, before: nil)
        }
    }

    private func sectionHeader(_ section: SidebarSection) -> some View {
        HStack(spacing: 6) {
            if sidebar.isEditing {
                removeButton { sidebar.remove(section.id) }
                if section.kind == .smart {
                    Image(systemName: "sparkle")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.color("accent.ink"))
                }
            } else if section.kind == .smart {
                Image(systemName: "sparkle")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color("accent.ink"))
            }
            title(section.name, id: section.id, primary: false, sectionHeader: true)
            Spacer(minLength: 0)
            if sidebar.isEditing {
                dragHandle("section:\(section.id.uuidString)")
            }
        }
        .padding(.top, 20)
        .padding(.bottom, 6)
        .contentShape(Rectangle())
        .onTapGesture { sidebar.selectedID = section.id }
        .onDrop(of: [.plainText], isTargeted: nil) { providers in
            sidebar.handleDrop(providers, section: section.id, before: nil)
        }
    }

    private func row(shortcut: SidebarShortcut, section: UUID?) -> some View {
        let unavailable = shortcut.isUnavailable { sidebar.exists($0) }
        let selected = sidebar.selectedID == shortcut.id
        return HStack(spacing: 6) {
            if sidebar.isEditing {
                if shortcut.role == .shortcut {
                    removeButton { sidebar.remove(shortcut.id) }
                } else {
                    Image(systemName: "lock")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.color("text.tertiary"))
                        .frame(width: 16, height: 16)
                }
            }
            icon(shortcut, selected: selected, muted: unavailable)
            title(shortcut.label, id: shortcut.id, primary: true, sectionHeader: false, muted: unavailable, selected: selected)
            if unavailable {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color("warning.ink"))
            }
            Spacer(minLength: 0)
            if sidebar.isEditing, shortcut.role == .shortcut {
                dragHandle("row:\(shortcut.id.uuidString)")
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 28)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(theme.color("selection"))
            }
        }
        .contentShape(Rectangle())
        .help(unavailable ? "Not available" : shortcut.tooltip)
        .onTapGesture(count: 2) {
            guard sidebar.isEditing else { return }
            sidebar.beginRename(id: shortcut.id, text: shortcut.label)
        }
        .onTapGesture {
            open(shortcut, unavailable: unavailable)
        }
        .contextMenu {
            if shortcut.customLabel != nil {
                Button("Use Original Name") { sidebar.useOriginalName(shortcut.id) }
            }
            if unavailable {
                Button("Locate…") {
                    sidebar.pendingUnavailable = shortcut.id
                    sidebar.locatePending()
                }
                Button("Remove Shortcut") { sidebar.remove(shortcut.id) }
            }
        }
        .onDrop(of: [.fileURL, .plainText], isTargeted: nil) { providers in
            guard let section else { return false }
            return sidebar.handleDrop(providers, section: section, before: shortcut.id)
        }
    }

    private func volumeRow(_ volume: SidebarVolume, section: UUID) -> some View {
        return HStack(spacing: 6) {
            if sidebar.isEditing {
                removeButton { sidebar.hideVolume(path: volume.path, section: section) }
            }
            Image(systemName: volume.isInternal ? "internaldrive" : "externaldrive")
                .font(.system(size: 13))
                .foregroundStyle(theme.color("text.secondary"))
                .frame(width: 16, height: 16)
            Text(volume.name)
                .font(.system(size: 13))
                .foregroundStyle(theme.color("text.primary"))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .frame(height: 28)
        .contentShape(Rectangle())
        .help(volume.path)
        .onTapGesture {
            sidebar.selectedID = nil
            session.isShowingFolder = true
            session.show(URL(fileURLWithPath: volume.path, isDirectory: true))
        }
    }

    private func addFolderRow(_ section: SidebarSection) -> some View {
        let enabled = sidebar.editor.layout.canAddItem(to: section.id)
        return Button {
            sidebar.addFolder(to: section.id)
        } label: {
            Text(enabled ? "+ Add Folder…" : SidebarLayout.itemLimitReason)
                .font(.system(size: 13))
                .foregroundStyle(theme.color(enabled ? "text.secondary" : "text.tertiary"))
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .padding(.leading, 22)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(theme.color("stroke.hairline"), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .padding(.vertical, 4)
    }

    private var editFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                sidebar.addSection()
            } label: {
                Text(sidebar.editor.layout.canAddSection ? "+ New Section" : SidebarLayout.sectionLimitReason)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.color("text.secondary"))
            }
            .buttonStyle(.plain)
            .disabled(!sidebar.editor.layout.canAddSection)
            Text("+ Smart Section…")
                .font(.system(size: 13))
                .foregroundStyle(theme.color("text.tertiary"))
                .help("Smart lists come in a later version")
            Rectangle().fill(theme.color("stroke.hairline")).frame(height: 1).padding(.vertical, 4)
            Button("Templates…") { sidebar.showTemplates = true }
                .buttonStyle(.plain)
                .foregroundStyle(theme.color("text.secondary"))
            Button("Reset to Default…") { sidebar.showResetConfirm = true }
                .buttonStyle(.plain)
                .foregroundStyle(theme.color("text.secondary"))
        }
        .font(.system(size: 13))
        .padding(.top, 16)
        .padding(.leading, 4)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(sidebar.macName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
            if let free = sidebar.bytesFree, let total = sidebar.bytesTotal, total > 0 {
                let used = min(1, max(0, 1 - Double(free) / Double(total)))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.color("fill.track"))
                        Capsule()
                            .fill(theme.color("accent.fill"))
                            .frame(width: max(4, geo.size.width * used))
                            .overlay(alignment: .trailing) {
                                Rectangle().fill(theme.color("accent.ink")).frame(width: 1)
                            }
                    }
                }
                .frame(height: 4)
                Text("\(ByteText.format(free)) free")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color("text.secondary"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }

    @ViewBuilder
    private func title(_ text: String, id: UUID, primary: Bool, sectionHeader: Bool, muted: Bool = false, selected: Bool = false) -> some View {
        let token = selected ? "accent.onFill" : ((muted || sectionHeader) ? "text.tertiary" : "text.primary")
        if sidebar.renameID == id {
            TextField("", text: $sidebar.renameText)
                .textFieldStyle(.plain)
                .font(.system(size: sectionHeader ? 11 : 13, weight: sectionHeader ? .semibold : .regular))
                .foregroundStyle(theme.color(token))
                .onSubmit { sidebar.commitRename() }
                .focused($focusedRename, equals: id)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.color("accent.ink")).frame(height: 1)
                }
        } else {
            Text(text)
                .font(.system(size: sectionHeader ? 11 : 13, weight: sectionHeader ? .semibold : .regular))
                .foregroundStyle(theme.color(token))
                .lineLimit(1)
                .onTapGesture(count: 2) {
                    guard sidebar.isEditing else { return }
                    sidebar.beginRename(id: id, text: text)
                }
        }
    }

    private func icon(_ shortcut: SidebarShortcut, selected: Bool, muted: Bool = false) -> some View {
        Group {
            if shortcut.role == .page {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(theme.color(shortcut.colourToken ?? "accent.fill"))
                    .frame(width: 10, height: 10)
            } else {
                Image(systemName: shortcut.symbolName)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.color(iconToken(shortcut, selected: selected, muted: muted)))
            }
        }
        .frame(width: 16, height: 16)
    }

    private func iconToken(_ shortcut: SidebarShortcut, selected: Bool, muted: Bool) -> String {
        if selected { return "accent.onFill" }
        if muted { return "text.tertiary" }
        if shortcut.role == .shortcut || FolderSlots.isWellKnown(shortcut.label) {
            return FolderSlots.token(forName: shortcut.label)
        }
        return "text.secondary"
    }

    private func removeButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "minus")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(theme.color("text.primary"))
                .frame(width: 16, height: 16)
                .background(theme.color("bg.raised"), in: Circle())
                .overlay(Circle().strokeBorder(theme.color("stroke.hairline"), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help("Remove")
    }

    private func dragHandle(_ payload: String) -> some View {
        Image(systemName: "circle.grid.3x2.fill")
            .font(.system(size: 9))
            .foregroundStyle(theme.color("text.tertiary"))
            .frame(width: 16, height: 16)
            .onDrag { NSItemProvider(object: payload as NSString) }
            .help("Drag to reorder")
    }

    private func open(_ shortcut: SidebarShortcut, unavailable: Bool) {
        sidebar.selectedID = shortcut.id
        if sidebar.isEditing { return }
        if unavailable {
            sidebar.pendingUnavailable = shortcut.id
            return
        }
        switch shortcut.role {
        case .home:
            session.isShowingFolder = false
        case .page:
            session.isShowingFolder = false
        case .shortcut:
            guard let path = shortcut.path else { return }
            session.isShowingFolder = true
            session.show(URL(fileURLWithPath: path, isDirectory: true))
        }
    }

    private func label(for id: UUID) -> String {
        let layout = sidebar.editor.layout
        if layout.home.id == id { return layout.home.label }
        if layout.page.id == id { return layout.page.label }
        if let section = layout.section(id: id) { return section.name }
        for section in layout.sections {
            if let item = section.items.first(where: { $0.id == id }) { return item.label }
        }
        return ""
    }

    private func watchVolumes() async {
        sidebar.refreshFacts()
        let center = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification
        ]
        let tokens = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in sidebar.refreshFacts() }
            }
        }
        try? await Task.sleep(for: .seconds(60 * 60 * 24 * 365))
        for token in tokens { center.removeObserver(token) }
    }
}

private struct TemplatePickerSheet: View {
    @Environment(\.theme) private var theme
    @Bindable var sidebar: SidebarController

    var body: some View {
        let places = sidebar.currentPlaces()
        let outcome = sidebar.editor.layout.applying(sidebar.templateID, places: places, keepOwn: sidebar.keepOwnSections)
        VStack(alignment: .leading, spacing: 16) {
            Text("Sidebar templates")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
            HStack(alignment: .top, spacing: 16) {
                templateList
                    .frame(width: 200)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 12) {
                        mini("Now", rows: nowRows(sidebar.editor.layout))
                        mini("After", rows: outcome.layout.afterRows(comparedWith: sidebar.editor.layout))
                    }
                    changeSummary(outcome.change)
                    Toggle("Keep my own sections", isOn: $sidebar.keepOwnSections)
                        .font(.system(size: 13))
                        .toggleStyle(.checkbox)
                }
            }
            HStack {
                if sidebar.editor.canRestorePrevious {
                    Button("Restore Previous Sidebar") { sidebar.restorePrevious() }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.color("text.secondary"))
                }
                Button("Reset to Default…") { sidebar.showResetConfirm = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.color("text.secondary"))
                Spacer()
                Button("Cancel") { sidebar.showTemplates = false }
                    .keyboardShortcut(.cancelAction)
                Button("Apply Template") { sidebar.applySelectedTemplate() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.color("accent.ink"))
            }
            .font(.system(size: 13))
        }
        .padding(20)
        .frame(width: 720, height: 500)
        .background(theme.color("bg.raised"))
    }

    private var templateList: some View {
        VStack(spacing: 4) {
            ForEach(SidebarTemplate.allCases, id: \.self) { template in
                Button {
                    sidebar.templateID = template
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: template.symbolName)
                            .font(.system(size: 14))
                            .foregroundStyle(theme.color(template.colourToken + ".on"))
                            .frame(width: 28, height: 28)
                            .background(theme.color(template.colourToken), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(template.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(theme.color("text.primary"))
                            Text(template.summary)
                                .font(.system(size: 11))
                                .foregroundStyle(theme.color("text.secondary"))
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .background {
                        if sidebar.templateID == template {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(theme.color("selection"))
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private func changeSummary(_ change: TemplateChange) -> some View {
        let kept = change.added.map { "+ \($0)" } + change.removed.map { "− \($0)" }
            + (change.kept.isEmpty ? [] : ["Kept: " + change.kept.joined(separator: ", ")])
        return VStack(alignment: .leading, spacing: 2) {
            if !kept.isEmpty {
                Text(kept.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color("text.secondary"))
            }
            if !change.skipped.isEmpty {
                Text("Skipped: " + change.skipped.joined(separator: ", "))
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color("warning.ink"))
            }
            if kept.isEmpty && change.skipped.isEmpty {
                Text("No change")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color("text.secondary"))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func nowRows(_ layout: SidebarLayout) -> [TemplatePreviewRow] {
        var rows = [
            TemplatePreviewRow(title: layout.home.label, struck: false, added: false, indent: false),
            TemplatePreviewRow(title: layout.page.label, struck: false, added: false, indent: false)
        ]
        for section in layout.sections {
            rows.append(TemplatePreviewRow(title: section.name, struck: false, added: false, indent: false))
            for item in section.items.prefix(4) {
                rows.append(TemplatePreviewRow(title: item.label, struck: false, added: false, indent: true))
            }
        }
        return rows
    }

    private func mini(_ heading: String, rows: [TemplatePreviewRow]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(heading)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.color("text.tertiary"))
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 4) {
                        if row.added {
                            Circle().fill(theme.color("success.fill"))
                                .overlay(Circle().strokeBorder(theme.color("success.ink"), lineWidth: 1))
                                .frame(width: 6, height: 6)
                        }
                        Text(row.title)
                            .font(.system(size: row.indent ? 11 : 11, weight: row.indent ? .regular : .semibold))
                            .strikethrough(row.struck)
                            .foregroundStyle(theme.color(row.struck ? "text.tertiary" : (row.indent ? "text.secondary" : "text.primary")))
                            .padding(.leading, row.indent ? 8 : 0)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(theme.color("bg.window"), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct EverydayPage: View {
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(theme.color("accent.fill"))
                .frame(width: 18, height: 18)
            Text("Everyday")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
            Text("This row is your way back. A page for gathering files comes later. Nothing is moved.")
                .font(.system(size: 13))
                .foregroundStyle(theme.color("text.secondary"))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
        .navigationTitle("Everyday")
    }
}
#endif
