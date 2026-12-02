import Testing
@testable import MorrowReader

struct PDFSearchResultsTests {
    @Test func countersAlwaysDescribeTheirOwnQuery() {
        let first = PDFSearchResults(query: "t", label: "1 / 150", count: 150, index: 0)
        let next = PDFSearchResults(query: "tr", label: "1 / 11", count: 11, index: 0)

        #expect(first.isCurrent(for: "t"))
        #expect(!first.isCurrent(for: "tr"))
        #expect(next.isCurrent(for: "tr"))
        #expect(next.label == "1 / 11")
    }
}
