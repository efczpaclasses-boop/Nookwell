#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import NookwellCore
import SwiftUI

/// Folder silhouette with a short tab in the centre. The front panel is frosted: system material plus the pastel fill.
struct FolderBackShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width * 0.12
        let tabHeight = rect.height * 0.16
        let tabWidth = rect.width * 0.38
        let tabX = (rect.width - tabWidth) / 2
        var path = Path()
        path.addRoundedRect(
            in: CGRect(x: tabX, y: 0, width: tabWidth, height: tabHeight + radius),
            cornerSize: CGSize(width: radius * 0.65, height: radius * 0.65)
        )
        path.addRoundedRect(
            in: CGRect(x: 0, y: tabHeight, width: rect.width, height: rect.height - tabHeight),
            cornerSize: CGSize(width: radius, height: radius)
        )
        return path
    }
}

struct FolderCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    var item: CatalogItem
    var width: CGFloat
    var session: BrowserSession

    @State private var hovered = false
    @State private var peeks: [NSImage] = []

    private var folderURL: URL {
        FolderURL.normalize(session.currentURL.appendingPathComponent(item.name, isDirectory: true))
    }

    private var selected: Bool { session.selection == item.id }

    var body: some View {
        VStack(spacing: 8) {
            tile
            Text(item.name)
                .font(.system(size: 13))
                .foregroundStyle(theme.color("text.primary"))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(width: width)
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? theme.color("selection") : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.color("accent.ink"), lineWidth: selected ? 2 : 0)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { hovered = $0 }
        .gesture(TapGesture(count: 2).onEnded { session.open(item) })
        .simultaneousGesture(TapGesture().onEnded { session.selection = item.id })
        .onDrag { NSItemProvider(object: folderURL as NSURL) }
        .contextMenu { itemMenu }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityHint("Opens this folder")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { session.open(item) }
        .task(id: folderURL) { await measure() }
        .task(id: peekKey) { await loadPeeks() }
    }

    private var tile: some View {
        let height = width * 0.78
        return ZStack(alignment: .top) {
            FolderBackShape()
                .fill(theme.color("folder.plain"))
                .overlay(
                    FolderBackShape().stroke(theme.color("folder.plain.ink").opacity(0.25), lineWidth: 1)
                )
            if !peeks.isEmpty {
                HStack(spacing: 4) {
                    ForEach(Array(peeks.enumerated()), id: \.offset) { _, image in
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 28, height: 20)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    }
                }
                .padding(.top, height * 0.20)
            }
            frontPanel
                .padding(.top, height * 0.26)
                .padding(.horizontal, width * 0.045)
                .padding(.bottom, height * 0.04)
        }
        .frame(width: width, height: height)
        .overlay(alignment: .topTrailing) { hoverMenu }
    }

    private var frontPanel: some View {
        let fill = theme.color("folder.plain")
        let shape = RoundedRectangle(cornerRadius: width * 0.1, style: .continuous)
        return shape
            .fill(.ultraThinMaterial)
            .overlay(
                shape.fill(
                    LinearGradient(
                        colors: [fill.opacity(0.75), fill.opacity(0.95)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            )
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(theme.color("bg.card", appearance: .light).opacity(0.45))
                    .frame(height: 1)
                    .padding(.horizontal, 8)
            }
            .overlay(shape.strokeBorder(theme.color("folder.plain.ink").opacity(0.25), lineWidth: 1))
            .overlay {
                Image(systemName: "folder")
                    .font(.system(size: width * 0.22))
                    .foregroundStyle(glyph)
            }
            .overlay(alignment: .bottomLeading) {
                Text(summary)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.color("text.primary", appearance: .light))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(pillFill, in: Capsule())
                    .padding(6)
            }
    }

    private var summary: String {
        let facts = session.facts(for: folderURL)
        return FolderText.folderSummary(
            count: facts?.itemCount,
            bytes: facts?.totalBytes,
            sizeReady: facts?.sizeReady == true
        )
    }

    private var glyph: Color {
        if colorScheme == .dark {
            return theme.color("text.primary", appearance: .light).opacity(0.8)
        }
        return theme.color("folder.plain.ink", appearance: .light)
    }

    private var pillFill: Color {
        theme.color("bg.card", appearance: .light).opacity(colorScheme == .dark ? 0.55 : 0.70)
    }

    @ViewBuilder
    private var hoverMenu: some View {
        if hovered {
            ItemMenuButton(session: session, item: item)
                .padding(6)
        }
    }

    @ViewBuilder
    private var itemMenu: some View {
        Button("Open") { session.open(item) }
        Button("Show in Finder") { session.reveal(item) }
    }

    private var peekKey: String {
        session.facts(for: folderURL)?.previewNames.joined(separator: "\n") ?? ""
    }

    private func measure() async {
        if session.facts(for: folderURL) != nil { return }
        let url = folderURL
        let flag = CancelFlag()
        let facts = await withTaskCancellationHandler {
            await Task.detached(priority: .utility) {
                FolderMeasure().inspect(url, shouldCancel: { flag.cancelled })
            }.value
        } onCancel: {
            flag.cancel()
        }
        guard !Task.isCancelled else { return }
        session.remember(facts, for: url)
    }

    private func loadPeeks() async {
        let names = session.facts(for: folderURL)?.previewNames ?? []
        guard !names.isEmpty else {
            peeks = []
            return
        }
        var images: [NSImage] = []
        for name in names.prefix(3) {
            if Task.isCancelled { return }
            let child = folderURL.appendingPathComponent(name)
            if let image = await ThumbnailLoader.shared.thumbnail(
                for: child,
                pointSize: CGSize(width: 36, height: 28)
            ) {
                images.append(image)
            }
        }
        if !Task.isCancelled { peeks = images }
    }
}

struct FileCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    var item: CatalogItem
    var width: CGFloat
    var session: BrowserSession

    @State private var hovered = false
    @State private var thumbnail: NSImage?
    @State private var pixels: String?
    @State private var durationText: String?

    private var fileURL: URL {
        session.currentURL.appendingPathComponent(item.name, isDirectory: false)
    }

    private var selected: Bool { session.selection == item.id }
    private var kind: FileKind { item.fileKind ?? .other }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            preview
            footer
        }
        .background(theme.color(hovered && !selected ? "bg.cardHover" : "bg.card"))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(theme.color("stroke.hairline"), lineWidth: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(theme.color("accent.ink"), lineWidth: selected ? 2 : 0)
        )
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? theme.color("selection") : Color.clear)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovered = $0 }
        .gesture(TapGesture(count: 2).onEnded { session.open(item) })
        .simultaneousGesture(TapGesture().onEnded { session.selection = item.id })
        .onDrag { NSItemProvider(object: fileURL as NSURL) }
        .contextMenu {
            Button("Open") { session.open(item) }
            Button("Show in Finder") { session.reveal(item) }
        }
        .overlay(alignment: .topTrailing) {
            if hovered {
                ItemMenuButton(session: session, item: item)
                    .padding(6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(kind.label)")
        .accessibilityHint("Opens in the usual app")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { session.open(item) }
        .task(id: fileURL) { await loadThumbnail() }
        .task(id: fileURL) { await loadMeta() }
    }

    private var preview: some View {
        ZStack {
            theme.color(kind.fillToken)
            Image(systemName: kind.symbolName)
                .font(.system(size: width * 0.22))
                .foregroundStyle(glyph)
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.color("bg.cardHover"))
            }
            if let durationText {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(durationText)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.color("bg.card", appearance: .light))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                theme.color("text.primary", appearance: .light).opacity(0.72),
                                in: Capsule()
                            )
                            .padding(6)
                    }
                }
            }
        }
        .aspectRatio(4 / 3, contentMode: .fit)
        .frame(width: width)
        .clipped()
    }

    private var footer: some View {
        HStack(alignment: .top, spacing: 6) {
            Text(FolderText.badgeLetters(filename: item.name))
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(theme.color("accent.onFill"))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .frame(minWidth: 14, minHeight: 14)
                .padding(.horizontal, 2)
                .background(theme.color(kind.fillToken), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(theme.color(kind.inkToken), lineWidth: 1)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.color("text.primary"))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(meta)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color("text.secondary"))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(width: width, height: footerHeight, alignment: .center)
    }

    private var meta: String {
        FolderText.fileMeta(kind: kind, byteSize: item.byteSize, pixels: pixels, duration: durationText)
    }

    private var footerHeight: CGFloat {
        if width <= 112 { return 40 }
        if width >= 196 { return 52 }
        return 44
    }

    private var glyph: Color {
        if colorScheme == .dark {
            return theme.color("text.primary", appearance: .light).opacity(0.8)
        }
        return theme.color(kind.inkToken, appearance: .light)
    }

    private func loadThumbnail() async {
        let image = await ThumbnailLoader.shared.thumbnail(
            for: fileURL,
            pointSize: CGSize(width: width, height: width * 0.75)
        )
        if !Task.isCancelled { thumbnail = image }
    }

    private func loadMeta() async {
        if kind == .image {
            let url = fileURL
            let size = await Task.detached(priority: .utility) {
                MediaFacts.pixelSize(at: url)
            }.value
            if !Task.isCancelled, let size {
                pixels = "\(size.width) × \(size.height)"
            }
        } else if kind == .video {
            let seconds = await MediaFacts.durationSeconds(at: fileURL)
            if !Task.isCancelled, let seconds {
                durationText = FolderText.duration(seconds)
            }
        }
    }
}

private struct ItemMenuButton: View {
    @Environment(\.theme) private var theme
    var session: BrowserSession
    var item: CatalogItem

    var body: some View {
        Menu {
            Button("Open") { session.open(item) }
            Button("Show in Finder") { session.reveal(item) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.color("text.primary"))
                .frame(width: 22, height: 22)
                .background(theme.color("bg.raised"), in: Circle())
                .overlay(Circle().strokeBorder(theme.color("stroke.hairline"), lineWidth: 1))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 22, height: 22)
        .help("More")
    }
}
#endif
