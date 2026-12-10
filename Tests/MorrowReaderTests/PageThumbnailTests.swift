import AppKit
import PDFKit
import Testing
@testable import MorrowReader

@MainActor
struct PageThumbnailTests {
    @Test func rendersAndCachesIndividualPagesAndClearsTheCacheOnDocumentChange() throws {
        let model = ReaderModel()
        model.openSample()
        let first = try #require(model.thumbnail(for: 0))
        let second = try #require(model.thumbnail(for: 1))
        #expect(first === model.thumbnail(for: 0))
        #expect(first !== second)
        #expect(first.size.height > first.size.width)
        #expect(model.thumbnail(for: -1) == nil)
        #expect(model.thumbnail(for: model.pageCount) == nil)

        let data = try #require(model.document?.dataRepresentation())
        model.open(data: data, title: "Another document.pdf")
        let reopened = try #require(model.thumbnail(for: 0))
        #expect(reopened !== first)
    }
}
