import AppKit
import SwiftUI
import Testing
@testable import MorrowReader

@Suite("Window titlebar double-click")
@MainActor
struct WindowTitlebarMonitorTests {
    @Test func doubleClickingBlankTitlebarZooms() throws {
        let window = try makeWindow()
        let contentView = try #require(window.contentView)
        contentView.addSubview(WindowDragHandle(frame: NSRect(x: 140, y: contentView.bounds.maxY - 36, width: 340, height: 36)))
        let event = try clickEvent(in: window, at: windowPoint(NSPoint(x: 300, y: contentView.bounds.maxY - 18), in: contentView))
        #expect(WindowTitlebarHitTesting.dragHandle(for: event, in: window) != nil)
        window.close()
    }

    @Test func flippedTitlebarUsesTheSameTopEdge() throws {
        let window = try makeWindow()
        let contentView = FlippedContentView(frame: NSRect(x: 0, y: 0, width: 600, height: 100))
        window.contentView = contentView
        contentView.addSubview(WindowDragHandle(frame: NSRect(x: 140, y: 0, width: 340, height: 36)))
        let event = try clickEvent(in: window, at: windowPoint(NSPoint(x: 300, y: 18), in: contentView))
        #expect(WindowTitlebarHitTesting.dragHandle(for: event, in: window) != nil)
        window.close()
    }

    @Test func doubleClickingAButtonDoesNotZoom() throws {
        let window = try makeWindow()
        let button = NSButton(title: "Tab", target: nil, action: nil)
        button.frame = NSRect(x: 250, y: 5, width: 100, height: 20)
        let contentView = try #require(window.contentView)
        contentView.addSubview(button)
        let event = try clickEvent(in: window, at: windowPoint(NSPoint(x: 300, y: 18), in: contentView))
        #expect(WindowTitlebarHitTesting.dragHandle(for: event, in: window) == nil)
        window.close()
    }

    @Test func doubleClickingSwiftUIScaleControlsDoesNotZoomTheWindow() throws {
        let window = try makeWindow()
        defer { window.close() }
        let hosting = NSHostingView(rootView: HStack(spacing: 0) {
            WindowDragArea().frame(width: 480, height: 36)
            Button("缩小") {}.frame(width: 30, height: 36)
            Text("100%").frame(width: 60, height: 36)
            Button("放大") {}.frame(width: 30, height: 36)
        }.frame(maxHeight: .infinity, alignment: .top))
        window.contentView = hosting
        window.displayIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        let y = hosting.isFlipped ? 18 : hosting.bounds.maxY - 18
        let dragEvent = try clickEvent(in: window, at: windowPoint(NSPoint(x: 300, y: y), in: hosting))
        #expect(WindowTitlebarHitTesting.dragHandle(for: dragEvent, in: window) != nil)
        for x: CGFloat in [495, 540, 585] {
            let event = try clickEvent(in: window, at: windowPoint(NSPoint(x: x, y: y), in: hosting))
            #expect(WindowTitlebarHitTesting.dragHandle(for: event, in: window) == nil)
        }
    }

    @Test func doubleClickOutsideTitlebarDoesNotZoom() throws {
        let window = try makeWindow()
        let contentView = try #require(window.contentView)
        let event = try clickEvent(in: window, at: windowPoint(NSPoint(x: 300, y: 50), in: contentView))
        #expect(WindowTitlebarHitTesting.dragHandle(for: event, in: window) == nil)
        window.close()
    }

    @Test func doubleClickOnUnmarkedTitlebarSpaceDoesNotZoom() throws {
        let window = try makeWindow()
        defer { window.close() }
        let contentView = try #require(window.contentView)
        let event = try clickEvent(in: window, at: windowPoint(NSPoint(x: 540, y: contentView.bounds.maxY - 18), in: contentView))
        #expect(WindowTitlebarHitTesting.dragHandle(for: event, in: window) == nil)
    }

    @Test func doubleClickMustStartAndEndInTheDragArea() throws {
        let window = try makeWindow()
        defer { window.close() }
        let contentView = try #require(window.contentView)
        let handle = WindowDragHandle(frame: NSRect(x: 100, y: contentView.bounds.maxY - 36, width: 400, height: 36))
        contentView.addSubview(handle)
        let y = contentView.bounds.maxY - 18
        let outside = try clickEvent(in: window, at: windowPoint(NSPoint(x: 501, y: y), in: contentView), clickCount: 1)
        let inside = try clickEvent(in: window, at: windowPoint(NSPoint(x: 499, y: y), in: contentView))
        var doubleClick = WindowTitlebarDoubleClick()
        let consumedOutside = doubleClick.consume(outside)
        let consumedCrossing = doubleClick.consume(inside)
        #expect(!consumedOutside)
        #expect(!consumedCrossing)
        let firstInside = try clickEvent(in: window, at: windowPoint(NSPoint(x: 499, y: y), in: contentView), clickCount: 1)
        let consumedFirst = doubleClick.consume(firstInside)
        let consumedSecond = doubleClick.consume(inside)
        #expect(!consumedFirst)
        #expect(consumedSecond)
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

    private func clickEvent(in window: NSWindow, at point: NSPoint, clickCount: Int = 2) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: point,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: clickCount,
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
