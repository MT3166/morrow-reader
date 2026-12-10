import AppKit
import SwiftUI

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragHandle {
        WindowDragHandle()
    }

    func updateNSView(_ nsView: WindowDragHandle, context: Context) {}
}

final class WindowDragHandle: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}
