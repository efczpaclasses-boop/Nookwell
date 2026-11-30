#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import Combine
import NookwellCore
import SwiftUI

/// One of the two blurs in a window. Tiles, widgets and cards do not use this.
enum GlassRole {
    case window
    case sidebar

    var solidToken: String { self == .window ? "bg.window" : "bg.sidebar" }
    var glassToken: String { self == .window ? "glass.window" : "glass.sidebar" }
    var material: NSVisualEffectView.Material {
        self == .window ? .underWindowBackground : .sidebar
    }
}

struct GlassPanel: View {
    var role: GlassRole
    @Environment(\.theme) private var theme
    @State private var reduceTransparency = false

    var body: some View {
        let solid = GlassSurface.choice(reduceTransparency: reduceTransparency) == .solid
        return ZStack {
            if solid {
                theme.color(role.solidToken)
            } else {
                EffectBackdrop(material: role.material)
                theme.color(role.glassToken)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { readSetting() }
        .onReceive(NotificationCenter.default.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)) { _ in
            readSetting()
        }
    }

    private func readSetting() {
        reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }
}

private struct EffectBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}
#endif
