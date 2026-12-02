import AppKit
import SwiftUI

extension Notification.Name {
    static let readerFindRequested = Notification.Name("MorrowReader.findRequested")
}

/// PDFKit owns many editing commands while the canvas has focus. A local event
/// monitor keeps Command-F available to the reader without subclassing PDFView.
struct FindShortcutMonitor: NSViewRepresentable {
    @Binding var isFinding: Bool

    func makeCoordinator() -> Coordinator { Coordinator(isFinding: $isFinding) }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.start()
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.isFinding = $isFinding
        context.coordinator.startIfNeeded()
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator {
        var isFinding: Binding<Bool>
        private var monitor: Any?
        private var isStarted = false

        init(isFinding: Binding<Bool>) {
            self.isFinding = isFinding
        }

        func start() {
            guard !isStarted else { return }
            isStarted = true
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self,
                      event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                      event.charactersIgnoringModifiers?.lowercased() == "f",
                      let window = NSApp.keyWindow,
                      window.identifier?.rawValue == "reader" else { return event }
                isFinding.wrappedValue = true
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            isStarted = false
        }

        func startIfNeeded() { start() }
    }
}
