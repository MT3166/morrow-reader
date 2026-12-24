import AppKit
import PDFKit
import Testing
@testable import MorrowReader

struct ImmersiveViewportTests {
    @MainActor @Test func pageKeysMoveTheOriginalByOneReadingStep() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        defer { window.orderOut(nil) }
        let view = ReaderPDFView(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        view.displayMode = .singlePageContinuous
        view.document = makeDocument()
        view.scaleFactor = 1
        let viewport = ImmersiveViewport()
        viewport.connect(view)
        let input = ImmersiveInputView(frame: NSRect(x: 500, y: 0, width: 500, height: 400))
        input.viewport = viewport
        window.contentView?.addSubview(view)
        window.contentView?.addSubview(input)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        view.layoutSubtreeIfNeeded()
        view.go(to: try #require(view.document?.page(at: 0)))
        try await waitForReadingState {
            viewport.refresh()
            return viewport.pages.first?.index == 0
        }
        let initial = try #require(viewport.pages.first?.frame.minY)
        for code: UInt16 in [121, 116] {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            NSApp.sendEvent(event)
            viewport.refresh()
            let top = try #require(viewport.pages.first?.frame.minY)
            let expected = code == 121 ? initial - view.bounds.height * 0.9 : initial
            #expect(abs(top - expected) < 2)
        }
    }

    @MainActor @Test func visiblePagesFollowPDFScrollingAndRemainWithinProgressBounds() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let view = ReaderPDFView(frame: window.contentView!.bounds)
        view.displayMode = .singlePageContinuous
        view.displayBox = .cropBox
        view.document = makeDocument()
        window.contentView?.addSubview(view)
        window.makeKeyAndOrderFront(nil)
        view.layoutSubtreeIfNeeded()
        let viewport = ImmersiveViewport()
        viewport.connect(view)
        view.go(to: try #require(view.document?.page(at: 0)))
        try await waitForReadingState {
            viewport.refresh()
            return viewport.pages.first?.index == 0
        }
        #expect(viewport.pages.allSatisfy { (0...1).contains($0.progress) })

        let lastPage = try #require(view.document?.page(at: 2))
        view.go(to: lastPage)
        view.layoutSubtreeIfNeeded()
        viewport.refresh()
        #expect(viewport.pages.contains { $0.index == 2 })
        #expect(!viewport.pages.contains { $0.index == 0 })
        let scroll = try #require(view.documentView?.enclosingScrollView)
        let clip = scroll.contentView
        let documentView = try #require(scroll.documentView)
        var bottom = clip.bounds
        bottom.origin.y = documentView.isFlipped ? documentView.bounds.maxY - bottom.height : documentView.bounds.minY
        clip.scroll(to: clip.constrainBoundsRect(bottom).origin)
        scroll.reflectScrolledClipView(clip)
        viewport.refresh()
        let lastFrame = try #require(viewport.pages.first { $0.index == 2 })
        #expect(lastFrame.progress > 0.99)
        window.orderOut(nil)
    }

    @MainActor @Test func restoringPositionKeepsTheCurrentPageAfterLayout() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let view = ReaderPDFView(frame: window.contentView!.bounds)
        view.displayMode = .singlePageContinuous
        view.document = makeDocument()
        window.contentView?.addSubview(view)
        window.makeKeyAndOrderFront(nil)
        view.layoutSubtreeIfNeeded()
        let page = try #require(view.document?.page(at: 1))
        view.go(to: page)
        view.layoutSubtreeIfNeeded()
        let viewport = ImmersiveViewport()
        viewport.connect(view)
        viewport.preservePosition()
        view.setFrameSize(NSSize(width: 350, height: 400))
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPage === page)
        window.orderOut(nil)
    }

    @MainActor private func makeDocument() -> PDFDocument {
        let document = PDFDocument()
        for index in 0..<3 {
            let image = NSImage(size: NSSize(width: 400, height: 700))
            image.lockFocus()
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: 400, height: 700).fill()
            image.unlockFocus()
            document.insert(PDFPage(image: image)!, at: index)
        }
        return document
    }
}
