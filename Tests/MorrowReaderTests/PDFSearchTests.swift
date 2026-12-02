import PDFKit
import Testing
@testable import MorrowReader

@MainActor
struct PDFSearchTests {
    @Test func findsCaseInsensitiveMatchesAndCyclesWithWrapAround() throws {
        let model = ReaderModel()
        model.openSample()
        let controls = model.controls
        attachView(model)

        controls.search("READING")
        #expect(controls.searchQuery == "READING")
        #expect(controls.searchMatchCount == 8)
        #expect(controls.searchMatchIndex == 0)
        #expect(controls.currentSearchSelection?.pages.first === model.document?.page(at: 0))

        controls.showNextSearchMatch()
        #expect(controls.searchMatchIndex == 1)
        for _ in 0..<7 { controls.showNextSearchMatch() }
        #expect(controls.searchMatchIndex == 0)
        controls.showPreviousSearchMatch()
        #expect(controls.searchMatchIndex == 7)
    }

    @Test func emptyAndMissingQueriesClearSearchWithoutChangingTheSelection() throws {
        let model = ReaderModel()
        model.openSample()
        model.select("A small practice", page: 0)
        let selection = model.selection
        let controls = model.controls
        attachView(model)

        controls.search("not present in this sample")
        #expect(controls.searchMatchCount == 0)
        #expect(controls.searchMatchIndex == nil)
        #expect(controls.isShowingSearch == true)

        controls.search("   ")
        #expect(controls.searchQuery.isEmpty)
        #expect(controls.searchMatchCount == 0)
        #expect(controls.highlightedSelections == nil)
        #expect(model.selection == selection)
    }

    @Test func dismissRemovesHighlightsWithoutSendingTranslation() throws {
        let model = ReaderModel(approvedProviders: [.bilibili])
        model.openSample()
        let request = model.request
        let controls = model.controls
        attachView(model)

        controls.presentSearch()
        controls.search("translation")
        #expect(controls.searchMatchCount > 0)
        #expect(controls.highlightedSelections?.count == 5)
        #expect(model.request?.id == request?.id)

        controls.dismissSearch()
        #expect(controls.isShowingSearch == false)
        #expect(controls.searchQuery.isEmpty)
        #expect(controls.highlightedSelections == nil)
        #expect(model.request?.id == request?.id)
    }

    @Test func searchUpdatesDoNotReplaceTheSelectionUsedForTranslation() throws {
        let model = ReaderModel(approvedProviders: [.bilibili])
        model.openSample()
        let controls = model.controls
        let view = ReaderPDFView(frame: CGRect(x: 0, y: 0, width: 600, height: 500))
        view.document = model.document
        model.controls.view = view
        let coordinator = PDFCanvas.Coordinator(model: model)
        coordinator.connect(to: view)
        coordinator.installDocument(in: view)
        let selection = try #require(model.document?.findString("A small practice", withOptions: []).first)
        view.setCurrentSelection(selection, animate: false)
        coordinator.consumeSelectionChange()
        let request = model.request

        controls.search("translation")
        coordinator.consumeSelectionChange()

        #expect(model.selection?.text == "A small practice")
        #expect(model.request?.id == request?.id)
        #expect(controls.searchMatchCount == 5)

        controls.dismissSearch()
        #expect(view.currentSelection == nil)
        #expect(model.selection?.text == "A small practice")
    }

    @Test func selectingTheSameWordManuallyAfterSearchStillUpdatesTranslation() throws {
        let model = ReaderModel(approvedProviders: [.bilibili])
        model.openSample()
        let controls = model.controls
        let view = ReaderPDFView(frame: CGRect(x: 0, y: 0, width: 600, height: 500))
        view.document = model.document
        model.controls.view = view
        let coordinator = PDFCanvas.Coordinator(model: model)
        coordinator.connect(to: view)
        coordinator.installDocument(in: view)

        controls.search("translation")
        coordinator.consumeSelectionChange()
        let searchMatch = try #require(controls.currentSearchSelection)
        controls.dismissSearch()
        let otherSelection = try #require(model.document?.findString("A small practice", withOptions: []).first)
        view.setCurrentSelection(otherSelection, animate: false)
        coordinator.consumeSelectionChange()
        #expect(model.selection?.text == "A small practice")
        let requestBeforeSelection = model.request
        view.setCurrentSelection(searchMatch, animate: false)
        coordinator.consumeSelectionChange()

        #expect(model.selection?.text == "translation")
        #expect(model.request?.id != requestBeforeSelection?.id)
    }

    @Test func searchResultsAreOrderedByDocumentPages() throws {
        let model = ReaderModel()
        model.openSample()
        let document = try #require(model.document)
        attachView(model)
        model.controls.search("the")
        let pages = model.controls.searchMatches.compactMap { selection in
            selection.pages.first.map { document.index(for: $0) }
        }
        #expect(pages == pages.sorted())
    }

    private func attachView(_ model: ReaderModel) {
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 600, height: 500))
        view.document = model.document
        model.controls.view = view
    }
}
