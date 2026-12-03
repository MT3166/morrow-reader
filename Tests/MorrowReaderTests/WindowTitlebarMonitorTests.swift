import AppKit
import Testing
@testable import MorrowReader

@Suite("Window titlebar double-click")
@MainActor
struct WindowTitlebarMonitorTests {
    @Test func doubleClickingBlankTitlebarZooms() throws {
        let window = try makeWindow()
        let contentView = FlippedContentView(frame: NSRect(x: 0, y: 0, width: 600, height: 100))
        window.contentView = contentView
        let event = try clickEvent(in: window, at: windowPoint(NSPoint(x: 300, y: 18), in: contentView))
        #expect(WindowTitlebarDoubleClickPolicy.shouldZoom(event: event, window: window))
        window.close()
    }

    @Test func flippedTitlebarUsesTheSameTopEdge() throws {
        let window = try makeWindow()
        let contentView = FlippedContentView(frame: NSRect(x: 0, y: 0, width: 600, height: 100))
        window.contentView = contentView
        let event = try clickEvent(in: window, at: windowPoint(NSPoint(x: 300, y: 18), in: contentView))
        #expect(WindowTitlebarDoubleClickPolicy.shouldZoom(event: event, window: window))
        window.close()
    }

    @Test func doubleClickingAButtonDoesNotZoom() throws {
        let window = try makeWindow()
        let button = NSButton(title: "Tab", target: nil, action: nil)
        button.frame = NSRect(x: 250, y: 5, width: 100, height: 20)
        let contentView = try #require(window.contentView)
        contentView.addSubview(button)
        let event = try clickEvent(in: window, at: windowPoint(NSPoint(x: 300, y: 18), in: contentView))
        #expect(!WindowTitlebarDoubleClickPolicy.shouldZoom(event: event, window: window))
        window.close()
    }

    @Test func doubleClickOutsideTitlebarDoesNotZoom() throws {
        let window = try makeWindow()
        let contentView = try #require(window.contentView)
        let event = try clickEvent(in: window, at: windowPoint(NSPoint(x: 300, y: 50), in: contentView))
        #expect(!WindowTitlebarDoubleClickPolicy.shouldZoom(event: event, window: window))
        window.close()
    }

    private func makeWindow() throws -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 600, height: 100),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.identifier = NSUserInterfaceItemIdentifier("reader")
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private func clickEvent(in window: NSWindow, at point: NSPoint) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: point,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 2,
            pressure: 1
        ))
    }

    private func windowPoint(_ point: NSPoint, in view: NSView) -> NSPoint {
        view.convert(point, to: nil)
    }
}

private final class FlippedContentView: NSView {
    override var isFlipped: Bool { true }
}
