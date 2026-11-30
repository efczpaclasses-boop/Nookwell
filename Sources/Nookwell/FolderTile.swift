#if canImport(SwiftUI) && canImport(AppKit)
import NookwellCore
import SwiftUI

/// The one folder drawing. Faraz picked strip card (D14, shape B). A later shape replaces this case only.
enum FolderTileShape {
    case stripCard
    static let current = FolderTileShape.stripCard
}

/// Flat jewel card: lighter top strip, folded top-right corner. S is 112 pt wide and M is 148 pt wide.
struct FolderTile: View {
    @Environment(\.theme) private var theme
    var width: CGFloat
    var name: String
    var summary: String

    private var height: CGFloat { width * 0.78 }

    var body: some View {
        switch FolderTileShape.current {
        case .stripCard:
            stripCard
        }
    }

    private var stripCard: some View {
        let fill = FolderSlots.token(forName: name)
        let on = FolderSlots.onToken(forName: name)
        let fold = FolderSlots.foldToken(forName: name)
        let shape = RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
        return ZStack {
            shape.fill(theme.color(fill))
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [theme.color("sheen.strong"), theme.color("sheen.clear")],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: height * 0.36)
                Spacer(minLength: 0)
            }
            .clipShape(shape)
            VStack {
                HStack {
                    Spacer()
                    StripFold()
                        .fill(theme.color(fold))
                        .frame(width: width * 0.22, height: width * 0.2)
                }
                Spacer()
            }
            .clipShape(shape)
            shape.stroke(theme.color("sheen.edge"), lineWidth: 1)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Image(systemName: "folder")
                    .font(.system(size: width * 0.22, weight: .semibold))
                    .foregroundStyle(theme.color(on))
                Spacer(minLength: 0)
                Text(summary)
                    .font(.system(size: width <= 112 ? 9 : 11, weight: .semibold))
                    .foregroundStyle(theme.color("pill.text"))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(theme.color("pill.fill"), in: Capsule())
                    .padding(.bottom, width <= 112 ? 8 : 10)
            }
            .padding(.horizontal, 8)
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }
}

/// The turned top-right corner of the strip card.
struct StripFold: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY * 0.62))
        path.addLine(to: CGPoint(x: rect.maxX * 0.62, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
#endif
