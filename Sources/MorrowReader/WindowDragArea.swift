import AppKit
import SwiftUI

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragHandle {
        WindowDragHandle()
    }

    func updateNSView(_ nsView: WindowDragHandle, context: Context) {}
}

final class WindowDragHandle: NSView {
    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        if event.clickCount == 2 {
            window.makeFirstResponder(self)
            WindowZoomController.toggle(window)
        } else {
            window.performDrag(with: event)
        }
    }
}
