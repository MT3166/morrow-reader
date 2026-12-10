import AppKit

@MainActor
final class WindowTitlebarMonitor {
    private var monitor: Any?
    private var doubleClick = WindowTitlebarDoubleClick()

    init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.doubleClick.consume(event) == true ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

@MainActor
struct WindowTitlebarDoubleClick {
    private weak var previousHandle: WindowDragHandle?

    mutating func consume(_ event: NSEvent) -> Bool {
        let handle = event.window.flatMap { WindowTitlebarHitTesting.dragHandle(for: event, in: $0) }
        defer { previousHandle = handle }
        guard event.clickCount == 2, let handle, handle === previousHandle, let window = handle.window else { return false }
        WindowZoomController.toggle(window)
        return true
    }
}

@MainActor
enum WindowZoomController {
    static let normalFrameKey = "readerNormalWindowFrame"
    private static let minimumSize = NSSize(width: 860, height: 520)

    static func toggle(_ window: NSWindow, defaults: UserDefaults = .standard) {
        guard let screen = window.screen ?? NSScreen.main else { return }
        let maximumFrame = screen.visibleFrame

        if isMaximized(window.frame, maximumFrame: maximumFrame) {
            let fallback = defaultNormalFrame(in: maximumFrame)
            let saved = defaults.string(forKey: normalFrameKey).map(NSRectFromString)
            window.setFrame(restoredFrame(saved, maximumFrame: maximumFrame, fallback: fallback),
                            display: true)
        } else {
            defaults.set(NSStringFromRect(window.frame), forKey: normalFrameKey)
            window.setFrame(maximumFrame, display: true)
        }
    }

    static func isMaximized(_ frame: NSRect, maximumFrame: NSRect) -> Bool {
        frame.width >= maximumFrame.width - 1
            && frame.height >= maximumFrame.height - 1
            && frame.minX <= maximumFrame.minX + 1
            && frame.minY <= maximumFrame.minY + 1
    }

    static func restoredFrame(_ saved: NSRect?, maximumFrame: NSRect,
                              fallback: NSRect) -> NSRect {
        guard let saved,
              saved.width >= minimumSize.width,
              saved.height >= minimumSize.height,
              !isMaximized(saved, maximumFrame: maximumFrame) else {
            return fallback
        }
        return saved
    }

    static func defaultNormalFrame(in visibleFrame: NSRect) -> NSRect {
        let width = min(1240, max(minimumSize.width, visibleFrame.width - 120))
        let height = min(780, max(minimumSize.height, visibleFrame.height - 120))
        return NSRect(x: visibleFrame.midX - width / 2,
                      y: visibleFrame.midY - height / 2,
                      width: width, height: height)
    }
}

enum WindowTitlebarHitTesting {
    @MainActor
    static func dragHandle(for event: NSEvent, in window: NSWindow) -> WindowDragHandle? {
        guard event.type == .leftMouseDown,
              event.window === window,
              window.identifier?.rawValue == "reader", window.attachedSheet == nil,
              !window.styleMask.contains(.fullScreen),
              let contentView = window.contentView else { return nil }

        return dragHandle(in: contentView, at: event.locationInWindow)
    }

    @MainActor
    private static func dragHandle(in view: NSView, at point: NSPoint) -> WindowDragHandle? {
        guard !view.isHidden, view.bounds.contains(view.convert(point, from: nil)) else { return nil }
        if let handle = view as? WindowDragHandle { return handle }
        for child in view.subviews.reversed() {
            if let handle = dragHandle(in: child, at: point) { return handle }
        }
        return nil
    }
}
