import AppKit
import Testing
@testable import MorrowReader

@Suite("Window drag area")
@MainActor
struct WindowDragAreaTests {
    @Test func doubleClickTogglesBetweenMaximumAndNormalFrames() throws {
        _ = NSApplication.shared
        let visibleFrame = try #require(NSScreen.main?.visibleFrame)
        let initialFrame = WindowZoomController.defaultNormalFrame(in: visibleFrame)
        let defaults = try #require(UserDefaults(suiteName: "WindowDragAreaTests"))
        defaults.removeObject(forKey: WindowZoomController.normalFrameKey)
        let window = NSWindow(contentRect: initialFrame, styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setFrame(initialFrame, display: false)
        window.makeKeyAndOrderFront(nil)
        let handle = WindowDragHandle(frame: NSRect(x: 0, y: 0, width: 100, height: 36))
        window.contentView = handle

        WindowZoomController.toggle(window, defaults: defaults)
        #expect(WindowZoomController.isMaximized(window.frame, maximumFrame: visibleFrame))
        #expect(defaults.string(forKey: WindowZoomController.normalFrameKey) == NSStringFromRect(initialFrame))

        let maximumFrame = window.frame
        WindowZoomController.toggle(window, defaults: defaults)
        #expect(window.frame == initialFrame)
        #expect(window.frame != maximumFrame)
        window.close()
        defaults.removeObject(forKey: WindowZoomController.normalFrameKey)
    }

    @Test func maximumSavedNormalFrameFallsBackToReadingSize() {
        let maximum = NSRect(x: 0, y: 30, width: 1920, height: 1050)
        let fallback = WindowZoomController.defaultNormalFrame(in: maximum)
        let restored = WindowZoomController.restoredFrame(maximum, maximumFrame: maximum,
                                                          fallback: fallback)
        #expect(restored == fallback)
        #expect(restored.width < maximum.width)
        #expect(restored.height < maximum.height)
    }

}
