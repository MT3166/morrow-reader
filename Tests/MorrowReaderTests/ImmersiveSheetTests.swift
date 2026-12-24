import AppKit
import PDFKit
import Testing
@testable import MorrowReader

@MainActor
struct ImmersiveSheetTests {
    @Test func extractsPageInOrderWithoutModifyingIt() throws {
        let model = ReaderModel()
        model.openSample()
        let document = try #require(model.document)
        let page = try #require(document.page(at: 0))
        let original = try #require(page.string)
        let annotations = page.annotations.count
        let blocks = ImmersiveText.blocks(page: page, limit: 80)

        #expect(!blocks.isEmpty)
        #expect(blocks.map(\.id) == Array(blocks.indices))
        #expect(blocks.allSatisfy { !$0.text.isEmpty && $0.text.utf16.count <= 80 })
        let normalize: (String) -> String = { $0.filter { !$0.isWhitespace } }
        #expect(normalize(blocks.map(\.text).joined()) == normalize(original))
        #expect(blocks.contains { $0.bounds != nil })
        #expect(page.string == original)
        #expect(page.annotations.count == annotations)
    }

    @Test func rejectsNonPositiveLimitAndDoesNotInterceptPointerEvents() throws {
        let model = ReaderModel()
        model.openSample()
        let page = try #require(model.document?.page(at: 0))
        #expect(ImmersiveText.blocks(page: page, limit: 0).isEmpty)
        #expect(ImmersiveText.blocks(page: page, limit: -1).isEmpty)
        let view = ImmersiveSheetView(frame: CGRect(x: 0, y: 0, width: 200, height: 300))
        #expect(view.hitTest(CGPoint(x: 10, y: 10)) == nil)
    }

    @Test func onlyReflowMovesLongTextWithReadingProgress() throws {
        let model = ReaderModel()
        model.openSample()
        let page = try #require(model.document?.page(at: 0))
        let view = ImmersiveSheetView(frame: CGRect(x: 0, y: 0, width: 320, height: 440))
        let text = (1...200).map { String($0) + " translated paragraph" }.joined(separator: "\n")
        let block = ImmersiveBlock(id: 0, text: "source", bounds: nil, translation: text)
        func render(reflow: Bool, progress: CGFloat) throws -> Data {
            view.update(page: page, blocks: [block], reflow: reflow, progress: progress)
            let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 320, pixelsHigh: 440,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            let graphics = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = graphics
            view.draw(view.bounds)
            return try #require(bitmap.representation(using: .png, properties: [:]))
        }
        let layoutStart = try render(reflow: false, progress: 0)
        let layoutEnd = try render(reflow: false, progress: 1)
        let reflowStart = try render(reflow: true, progress: 0)
        let reflowEnd = try render(reflow: true, progress: 1)
        #expect(layoutStart == layoutEnd)
        #expect(reflowStart != reflowEnd)
    }
}
