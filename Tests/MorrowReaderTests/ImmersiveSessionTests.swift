import Testing
@testable import MorrowReader

@MainActor
struct ImmersiveSessionTests {
    @Test func selectionConsentDoesNotAuthorizePagesOrOtherEndpoints() {
        let first = TranslationSettings(endpoint: "https://first.example")
        let second = TranslationSettings(endpoint: "https://second.example")
        let model = ReaderModel(translationProvider: .deepLX, approvedProviders: [.deepLX], translationSettings: first)
        #expect(model.isTranslationEnabled)
        #expect(model.pageAccess(for: .deepLX) == .consent)
        model.immersive.approve(.deepLX, settings: first)
        #expect(model.pageAccess(for: .deepLX) == .approved)
        model.applyConfiguration(second, for: .deepLX)
        #expect(model.pageAccess(for: .deepLX) == .consent)
        #expect(!model.isTranslationEnabled)
        model.applyConfiguration(first, for: .deepLX)
        #expect(model.pageAccess(for: .deepLX) == .consent)
    }

    @Test func bothServicesRequireConsentAndSwitchingPrimaryRemovesDuplicate() {
        let model = ReaderModel(translationProvider: .google)
        model.immersive.approve(.google, settings: .init())
        model.immersive.selectSecondary(.bing)
        #expect(model.pageProviders == [.google, .bing])
        #expect(model.pageAccess(for: .bing) == .consent)
        model.useTranslationProvider(.bing)
        #expect(model.pageProviders == [.bing])
        #expect(model.immersive.secondary == nil)
        #expect(!model.isTranslationEnabled)
    }

    @Test func enteringAndLeavingReadingKeepsProgressAndResetsTemporaryLayout() {
        let model = ReaderModel()
        model.openSample()
        model.page = 1
        model.toggleImmersive()
        #expect(model.isImmersive)
        #expect(!model.immersive.showsToolbar && !model.immersive.showsOutline)
        #expect(model.page == 1)
        model.immersive.showsToolbar = true
        model.immersive.translationWidth = 450
        model.page = 2
        model.toggleImmersive()
        #expect(!model.isImmersive)
        #expect(model.page == 2)
        #expect(model.immersive.translationWidth == nil)
        #expect(!model.immersive.showsToolbar)
    }
}
