import AppKit
import SwiftUI

/// Transparent AppKit overlay that turns a click into `onClick` and a drag into a
/// multi-item NSDraggingSession (file URLs for files/images, strings for text).
struct DragSource: NSViewRepresentable {
    var onClick: () -> Void
    var itemsToDrag: () -> [ClipboardItem]

    func makeNSView(context: Context) -> DragSourceView {
        let v = DragSourceView()
        v.onClick = onClick
        v.itemsToDrag = itemsToDrag
        return v
    }

    func updateNSView(_ v: DragSourceView, context: Context) {
        v.onClick = onClick
        v.itemsToDrag = itemsToDrag
    }
}

final class DragSourceView: NSView, NSDraggingSource {
    var onClick: () -> Void = {}
    var itemsToDrag: () -> [ClipboardItem] = { [] }
    private var downEvent: NSEvent?
    private var dragging = false
    /// Keep the source alive for the whole session even if SwiftUI rebuilds the view.
    private static var activeSource: DragSourceView?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downEvent = event
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let down = downEvent else { return }
        let dx = event.locationInWindow.x - down.locationInWindow.x
        let dy = event.locationInWindow.y - down.locationInWindow.y
        guard hypot(dx, dy) > 4 else { return }
        dragging = true
        startDrag(with: down)
    }

    override func mouseUp(with event: NSEvent) {
        if !dragging { onClick() }
        downEvent = nil
        dragging = false
    }

    private func startDrag(with event: NSEvent) {
        let items = itemsToDrag()
        guard !items.isEmpty else { return }
        let local = convert(event.locationInWindow, from: nil)
        var dragItems: [NSDraggingItem] = []
        for (i, item) in items.enumerated() {
            let writer: NSPasteboardWriting
            if let url = item.fileURL, item.isVisual {
                writer = url as NSURL
            } else {
                writer = (item.text ?? "") as NSString
            }
            let di = NSDraggingItem(pasteboardWriter: writer)
            let image = Self.dragImage(for: item)
            let offset = CGFloat(min(i, 4)) * 6
            di.setDraggingFrame(NSRect(x: local.x - 32 + offset, y: local.y - 32 - offset, width: 64, height: 64),
                                contents: image)
            dragItems.append(di)
        }
        Self.activeSource = self
        NotchController.shared.isDraggingOut = true
        let session = beginDraggingSession(with: dragItems, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .pile
    }

    static func dragImage(for item: ClipboardItem) -> NSImage {
        if let thumb = ClipboardStore.shared.thumbnail(for: item) { return thumb }
        if item.isVisual { return ClipboardStore.shared.icon(for: item) }
        let img = NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: nil) ?? NSImage()
        return img
    }

    // MARK: NSDraggingSource

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        // Fade the notch out once the cursor leaves it, so targets underneath are reachable.
        guard let panel = window else { return }
        NotchController.shared.updateMousePassthrough(at: screenPoint)
        let outside = !NotchController.shared.shapeFrame.contains(screenPoint)
        if outside && panel.alphaValue > 0.5 {
            NotchController.shared.setPanelHiddenForDrag(true)
        } else if !outside && panel.alphaValue < 0.5 {
            NotchController.shared.setPanelHiddenForDrag(false)
        }
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        NotchController.shared.isDraggingOut = false
        let dropped = operation != []
        if dropped { NotchController.shared.collapse(restoreFocus: false) }
        NotchController.shared.setPanelHiddenForDrag(false)
        Self.activeSource = nil
    }
}
