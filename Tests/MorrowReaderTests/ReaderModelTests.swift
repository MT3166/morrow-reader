import Foundation
import PDFKit
import Testing
@testable import MorrowReader

@MainActor
struct ReaderModelTests {
    @Test func normalizesSelectionWithoutMergingWords() {
        let selection = ReaderSelection(text: "  A   meaningful\n phrase\r\n  ", page: 2)
        #expect(selection?.text == "A meaningful phrase")
        #expect(selection?.page == 2)
        #expect(ReaderSelection(text: "\n  ", page: 0) == nil)
    }

    @Test func lateResponseDoesNotReplaceNewSelection() throws {
        let model = ReaderModel(approvedProviders: [.bilibili])
        model.select("The first phrase.", page: 0)
        let first = try #require(model.request)
        model.select("The second phrase.", page: 1)
        let second = try #require(model.request)

        model.resolve("第一句。", for: first.id)
        #expect(model.translation == .loading)
        model.resolve("第二句。", for: second.id)
        #expect(model.translation == .translated("第二句。"))
        #expect(model.selection?.page == 1)
    }

    @Test func clearingSelectionInvalidatesOutstandingTranslation() throws {
        let model = ReaderModel(approvedProviders: [.bilibili])
        model.select("An old phrase.", page: 0)
        let old = try #require(model.request)
        model.select(nil, page: 0)

        model.resolve("旧译文", for: old.id)
        #expect(model.translation == .idle)
        #expect(model.selection == nil)
        #expect(model.request == nil)
    }

    @Test func failedTranslationCanRetryTheSameSelection() throws {
        let model = ReaderModel(approvedProviders: [.bilibili])
        model.select("A phrase.", page: 0)
        let initial = try #require(model.request)
        model.fail("稍后重试", for: initial.id)
        #expect(model.translation == .failed("稍后重试"))

        model.retryTranslation()
        let retry = try #require(model.request)
        #expect(retry.id != initial.id)
        #expect(retry.selection == initial.selection)
        #expect(retry.provider == initial.provider)
        #expect(model.translation == .loading)
    }

    @Test func selectionWaitsForAnExplicitProviderChoice() throws {
        let model = ReaderModel()
        model.select("Text from a PDF.", page: 0)
        #expect(model.request == nil)
        model.enableTranslation()
        let request = try #require(model.request)
        #expect(request.selection.text == "Text from a PDF.")
        #expect(request.provider == .bilibili)
    }

    @Test func switchingProvidersRejectsThePreviousProvidersResponse() throws {
        let model = ReaderModel(translationProvider: .google, approvedProviders: [.google, .bing])
        model.select("Text from a PDF.", page: 0)
        let previous = try #require(model.request)
        model.useTranslationProvider(.bing)
        let current = try #require(model.request)
        model.resolve("过期", for: previous.id)
        #expect(model.translation == .loading)
        #expect(current.provider == .bing)
        model.resolve("当前译文", for: current.id)
        #expect(model.translation == .translated("当前译文"))
    }

    @Test func switchingToAnUnapprovedProviderClearsTheResultWithoutSending() throws {
        let model = ReaderModel(approvedProviders: [.bilibili])
        model.select("Text from a PDF.", page: 0)
        let previous = try #require(model.request)
        model.resolve("旧译文", for: previous.id)
        model.useTranslationProvider(.bing)
        #expect(model.request == nil)
        #expect(model.translation == .idle)
        model.resolve("迟到译文", for: previous.id)
        #expect(model.translation == .idle)
    }

    @Test func changingServiceAddressClearsItsApprovalAndCancelsTheOldRequest() throws {
        let original = TranslationSettings(endpoint: "https://one.example/translate")
        let model = ReaderModel(translationProvider: .deepLX, approvedProviders: [.deepLX], translationSettings: original)
        model.select("Text from a PDF.", page: 0)
        let previous = try #require(model.request)
        #expect(previous.settings == original)
        let updated = TranslationSettings(endpoint: "https://two.example/translate")
        model.setTranslationSettings(updated)
        #expect(model.request == nil)
        #expect(!model.isTranslationEnabled)
        model.resolve("迟到译文", for: previous.id)
        #expect(model.translation == .idle)
        model.enableTranslation()
        #expect(model.request?.settings == updated)
    }

    @Test func aSavedApprovalDoesNotSendWhenTheConfigurationIsUnavailable() {
        let model = ReaderModel(translationProvider: .deepL, approvedProviders: [.deepL])
        model.select("Text from a PDF.", page: 0)
        #expect(!model.isTranslationEnabled)
        #expect(model.request == nil)
    }

    @Test func sampleHasRealSelectableTextAndOutlineDestinations() throws {
        let model = ReaderModel()
        model.openSample()
        let document = try #require(model.document)
        #expect(document.pageCount == 4)
        #expect(model.outline.map(\.title) == ["The Art of Noticing", "Words in Context", "Reading Across Languages", "A Practice for Tomorrow"])
        #expect(model.outline.map(\.page) == [0, 1, 2, 3])
        #expect(model.outline.first?.children.map(\.page) == [0])
        #expect(document.findString("Reading is a way of paying attention.", withOptions: []).count == 1)
        #expect(model.selection?.text == "Reading is a way of paying attention.")
        #expect(model.translation == .translated("阅读是一种留心体察的方式。"))
    }

    @Test func invalidDocumentKeepsCurrentPDFOpen() throws {
        let model = ReaderModel()
        model.openSample()
        let current = try #require(model.document)
        model.open(data: Data("invalid".utf8), title: "broken.pdf")
        #expect(model.document === current)
        #expect(model.errorMessage != nil)
    }

    @Test func regularPDFReplacesSampleAndClearsTranslation() throws {
        let model = ReaderModel()
        model.openSample()
        let other = PDFDocument()
        let samplePage = try #require(model.document?.page(at: 1))
        let data = try #require(samplePage.dataRepresentation)
        let standalone = try #require(PDFDocument(data: data))
        let page = try #require(standalone.page(at: 0))
        other.insert(page, at: 0)
        model.open(data: try #require(other.dataRepresentation()), title: "Test.pdf")
        #expect(model.title == "Test.pdf")
        #expect(model.pageCount == 1)
        #expect(model.outline.isEmpty)
        #expect(model.selection == nil)
        #expect(model.translation == .idle)
    }
}
