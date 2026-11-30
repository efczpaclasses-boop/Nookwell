#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import NookwellCore
import SwiftUI

/// Drags a file URL out of a card. AppKit's source mask is copy only, and modifier keys are ignored,
/// so Option, Command and Control cannot turn the drag into a move. Finder still performs the copy itself.
struct CopyOnlyFileDrag: NSViewRepresentable {
    var url: URL
    var onClick: (Int) -> Void

    func makeNSView(context: Context) -> CopyOnlyDragView {
        let view = CopyOnlyDragView()
        view.url = url
        view.onClick = onClick
        return view
    }

    func updateNSView(_ view: CopyOnlyDragView, context: Context) {
        view.url = url
        view.onClick = onClick
    }
}

final class CopyOnlyDragView: NSView, NSDraggingSource {
    var url: URL?
    var onClick: ((Int) -> Void)?
    private var origin: NSPoint?
    private var dragged = false

    override var isFlipped: Bool { true }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        nsDragOperation(DragOffer.cardDrag())
    }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    /// Leave the top-right corner free so the card's menu button still receives clicks.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if bounds.width > 36, local.x > bounds.width - 30, local.y < 30 { return nil }
        return super.hitTest(point)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        origin = event.locationInWindow
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin, let url, !dragged else { return }
        let point = event.locationInWindow
        guard hypot(point.x - origin.x, point.y - origin.y) > 4 else { return }
        dragged = true
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.draggingFrame = bounds
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if !dragged { onClick?(event.clickCount) }
        dragged = false
    }

    override func rightMouseDown(with event: NSEvent) {
        superview?.rightMouseDown(with: event)
    }
}

func nsDragOperation(_ offer: DragOffer) -> NSDragOperation {
    var mask: NSDragOperation = []
    if offer.contains(.copy) { mask.insert(.copy) }
    if offer.contains(.move) { mask.insert(.move) }
    if offer.contains(.link) { mask.insert(.link) }
    if offer.contains(.generic) { mask.insert(.generic) }
    return mask
}
#endif
