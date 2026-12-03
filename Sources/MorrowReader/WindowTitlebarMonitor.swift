import AppKit

@MainActor
final class WindowTitlebarMonitor {
    private var monitor: Any?

    init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            guard let window = event.window,
                  WindowTitlebarDoubleClickPolicy.shouldZoom(event: event, window: window) else {
                return event
            }
            WindowZoomController.toggle(window)
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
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

enum WindowTitlebarDoubleClickPolicy {
    static let titlebarHeight: CGFloat = 36

    @MainActor
    static func shouldZoom(event: NSEvent, window: NSWindow) -> Bool {
        guard event.type == .leftMouseDown,
              event.clickCount == 2,
              event.window === window,
              window.identifier?.rawValue == "reader",
              let contentView = window.contentView else { return false }

        let point = contentView.convert(event.locationInWindow, from: nil)
        let bounds = contentView.bounds
        let isInTitlebar = contentView.isFlipped
            ? point.y >= 0 && point.y < titlebarHeight
            : point.y >= bounds.maxY - titlebarHeight && point.y < bounds.maxY
        guard point.x >= 0, point.x < bounds.maxX, isInTitlebar else { return false }

        return !containsInteractiveControl(contentView.hitTest(point))
    }

    @MainActor
    private static func containsInteractiveControl(_ view: NSView?) -> Bool {
        var candidate = view
        while let current = candidate {
            if current is NSControl || current is NSTextView || current is NSScroller {
                return true
            }
            candidate = current.superview
        }
        return false
    }
}
