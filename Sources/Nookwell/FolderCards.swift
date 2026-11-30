#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import NookwellCore
import SwiftUI

struct FolderCard: View {
    @Environment(\.theme) private var theme
    var item: CatalogItem
    var width: CGFloat
    var session: BrowserSession

    @State private var hovered = false

    private var folderURL: URL {
        FolderURL.normalize(session.currentURL.appendingPathComponent(item.name, isDirectory: true))
    }

    private var selected: Bool { session.selection == item.id }

    var body: some View {
        VStack(spacing: 8) {
            tile
            Text(item.name)
                .font(.system(size: 13))
                .foregroundStyle(theme.color(selected ? "accent.onFill" : "text.primary"))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(width: width)
        }
        .padding(4)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.color("selection"))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.color("accent.ink"), lineWidth: selected ? 2 : 0)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { hovered = $0 }
        .overlay {
            CopyOnlyFileDrag(url: folderURL) { clicks in
                if clicks >= 2 { session.open(item) }
                else { session.selection = item.id }
            }
        }
        .contextMenu { itemMenu }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityHint("Opens this folder")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { session.open(item) }
        .task(id: folderURL) { await measure() }
    }

    private var tile: some View {
        FolderTile(width: width, name: item.name, summary: summary)
            .overlay(alignment: .topTrailing) { hoverMenu }
    }

    private var summary: String {
        let facts = session.facts(for: folderURL)
        return FolderText.folderSummary(
            count: facts?.itemCount,
            bytes: facts?.totalBytes,
            sizeReady: facts?.sizeReady == true
        )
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
}

struct FileCard: View {
    @Environment(\.theme) private var theme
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
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(theme.color("selection"))
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovered = $0 }
        .overlay {
            CopyOnlyFileDrag(url: fileURL) { clicks in
                if clicks >= 2 { session.open(item) }
                else { session.selection = item.id }
            }
        }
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
            theme.color(KindPaint.fillToken(filename: item.name, kind: kind))
            Image(systemName: kind == .image && KindPaint.fillToken(filename: item.name, kind: kind) == "kind.screenshot" ? "camera.viewfinder" : kind.symbolName)
                .font(.system(size: width * 0.22))
                .foregroundStyle(theme.color(KindPaint.onToken(filename: item.name, kind: kind)))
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
                            .foregroundStyle(theme.color("pill.text"))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.color("pill.fill"), in: Capsule())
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
                .foregroundStyle(theme.color(KindPaint.onToken(filename: item.name, kind: kind)))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .frame(minWidth: 14, minHeight: 14)
                .padding(.horizontal, 2)
                .background(theme.color(KindPaint.fillToken(filename: item.name, kind: kind)), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(theme.color(KindPaint.inkToken(filename: item.name, kind: kind)), lineWidth: 1)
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
