import AppKit
import PDFKit
import Testing
@testable import MorrowReader

struct ReaderLayoutTests {
    @Test func immersivePagesShareAvailableWidthOnWideAndNarrowScreens() {
        for width: CGFloat in [860, 1240, 1920, 2560] {
            let widths = ReaderPaneWidths(width: width, showsOutline: false, preferredOutline: 205,
                                          preferredTranslation: 310, immersive: true)
            #expect(widths.outline == 0)
            #expect(widths.document == widths.translation)
            #expect(widths.document + widths.translation + ReaderPaneWidths.dividerWidth == width)
        }
    }

    @Test func narrowWindowsKeepSpaceForAllThreePanes() {
        let widths = ReaderPaneWidths(width: 860, showsOutline: true, preferredOutline: 380, preferredTranslation: 580)
        #expect(widths.outline >= ReaderPaneWidths.minimumOutline)
        #expect(widths.translation >= ReaderPaneWidths.minimumTranslation)
        #expect(widths.document >= ReaderPaneWidths.minimumDocument)
        #expect(widths.outline + widths.document + widths.translation + 2 * ReaderPaneWidths.dividerWidth == 860)
    }

    @Test func eachDividerResizesItsOwnPaneWithoutMovingTheOther() {
        let initial = ReaderPaneWidths(width: 1240, showsOutline: true, preferredOutline: 205, preferredTranslation: 310)
        let left = initial.resizing(.outline, by: 80)
        #expect(left.outline == 285)
        #expect(left.translation == 310)
        #expect(left.document == initial.document - 80)
        let right = left.resizing(.translation, by: -90)
        #expect(right.outline == 285)
        #expect(right.translation == 400)
        #expect(right.document == left.document - 90)
        #expect(right.resizing(.translation, by: -10_000).document == ReaderPaneWidths.minimumDocument)
    }

    @Test func hidingTheOutlineReturnsItsWidthToTheDocument() {
        let open = ReaderPaneWidths(width: 1240, showsOutline: true, preferredOutline: 255, preferredTranslation: 370)
        let closed = ReaderPaneWidths(width: 1240, showsOutline: false, preferredOutline: 255, preferredTranslation: 370)
        #expect(closed.outline == 0)
        #expect(closed.translation == open.translation)
        #expect(closed.document == open.document + open.outline + ReaderPaneWidths.dividerWidth)
    }

    @MainActor @Test func pdfZoomCommandsChangeTheActualPDFKitScale() throws {
        _ = NSApplication.shared
        let model = ReaderModel()
        model.openSample()
        let view = ReaderPDFView(frame: NSRect(x: 0, y: 0, width: 620, height: 600))
        view.document = try #require(model.document)
        view.displayMode = .singlePageContinuous
        view.minScaleFactor = 0.15
        view.maxScaleFactor = 4
        model.controls.view = view

        model.controls.setZoom(1)
        #expect(abs(view.scaleFactor - 1) < 0.01)
        model.controls.zoomIn()
        #expect(view.scaleFactor > 1)
        model.controls.zoomOut()
        #expect(abs(view.scaleFactor - 1) < 0.01)
        model.controls.setZoom(100)
        #expect(abs(view.scaleFactor - 4) < 0.01)
        model.controls.fit()
        #expect(view.autoScales)
        #expect(abs(view.scaleFactor - view.scaleFactorForSizeToFit) < 0.01)
        view.setFrameSize(NSSize(width: 500, height: 600))
        view.layoutSubtreeIfNeeded()
        #expect(abs(view.scaleFactor - view.scaleFactorForSizeToFit) < 0.01)
        model.controls.setZoom(1.5)
        view.setFrameSize(NSSize(width: 700, height: 600))
        view.layoutSubtreeIfNeeded()
        #expect(abs(view.scaleFactor - 1.5) < 0.01)
    }

    @MainActor @Test func pdfWheelZoomAccumulatesAndRespectsDirectionAndLimits() throws {
        _ = NSApplication.shared
        let model = ReaderModel()
        model.openSample()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let view = ReaderPDFView(frame: window.contentView!.bounds)
        view.displayMode = .singlePageContinuous
        view.minScaleFactor = PDFControls.minimumZoom
        view.maxScaleFactor = PDFControls.maximumZoom
        view.document = try #require(model.document)
        view.controls = model.controls
        model.controls.view = view
        window.contentView?.addSubview(view)
        model.controls.setZoom(1)
        view.layoutSubtreeIfNeeded()
        let page = try #require(view.document?.page(at: 0))
        let bounds = page.bounds(for: view.displayBox)
        let pagePoint = CGPoint(x: bounds.midX, y: bounds.midY)

        view.zoomWheel(delta: 40, precise: true, reversed: false, at: view.convert(pagePoint, from: page))
        #expect(abs(view.scaleFactor - 1) < 0.01)
        view.zoomWheel(delta: 60, precise: true, reversed: false, at: view.convert(pagePoint, from: page))
        #expect(abs(view.scaleFactor - 1.2) < 0.01)
        view.zoomWheel(delta: 1, precise: false, reversed: true, at: view.convert(pagePoint, from: page))
        #expect(abs(view.scaleFactor - 1) < 0.01)
        model.controls.setZoom(PDFControls.maximumZoom)
        view.zoomWheel(delta: 1, precise: false, reversed: false, at: view.convert(pagePoint, from: page))
        #expect(abs(view.scaleFactor - PDFControls.maximumZoom) < 0.01)
        model.controls.setZoom(PDFControls.minimumZoom)
        view.zoomWheel(delta: -1, precise: false, reversed: false, at: view.convert(pagePoint, from: page))
        #expect(abs(view.scaleFactor - PDFControls.minimumZoom) < 0.01)
        view.removeFromSuperview()
    }
}
