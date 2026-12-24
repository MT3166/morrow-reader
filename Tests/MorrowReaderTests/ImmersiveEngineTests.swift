import Foundation
import PDFKit
import Testing
@testable import MorrowReader

@MainActor
func waitForReadingState(_ ready: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(10)
    while !ready() && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(ready())
}

@MainActor
struct ImmersiveEngineTests {
    @Test func interruptedPreviewStaysIncompleteAndCanBeRetried() async throws {
        let model = ReaderModel()
        model.openSample()
        var attempts = 0
        let engine = ImmersiveEngine(readBlocks: { _, _ in
            [ImmersiveBlock(id: 0, text: "source", bounds: nil)]
        }, translate: { _, _, _, _, _, progress in
            attempts += 1
            if attempts == 1 {
                progress("部分")
                throw TranslationAPI.Failure.interrupted
            }
            return "完整译文"
        })
        engine.focus(model: model, visible: [0], providers: [.bilibili], prefetch: false)
        try await waitForReadingState { engine.hasFailures }
        #expect(engine.pages[0]?.first?.partial == "部分")
        #expect(engine.pages[0]?.first?.translation == nil)
        engine.retry()
        try await waitForReadingState { engine.pages[0]?.first?.translation == "完整译文" }
        #expect(engine.pages[0]?.first?.partial == nil)
    }

    @Test func retryKeepsSuccessfulBlocksAndRetriesFailures() async throws {
        let model = ReaderModel()
        model.openSample()
        var attempts: [String: Int] = [:]
        let engine = ImmersiveEngine(readBlocks: { _, _ in
            [ImmersiveBlock(id: 0, text: "first", bounds: nil),
             ImmersiveBlock(id: 1, text: "second", bounds: nil)]
        }, translate: { text, _, _, _, _, _ in
            attempts[text, default: 0] += 1
            if text == "second" && attempts[text] == 1 { throw TranslationAPI.Failure.unavailable }
            return "translated \(text)"
        })
        engine.focus(model: model, visible: [0], providers: [.google], prefetch: false)
        try await waitForReadingState { engine.hasFailures }
        #expect(engine.pages[0]?.map(\.translation) == ["translated first", nil])
        #expect(engine.hasFailures)
        engine.retry()
        try await waitForReadingState { engine.pages[0]?.last?.translation != nil }
        #expect(engine.pages[0]?.map(\.translation) == ["translated first", "translated second"])
        #expect(!engine.hasFailures)
        #expect(attempts["first"] == 1)
        #expect(attempts["second"] == 2)
    }

    @Test func stopRejectsLateResultsAndRestoresCachedWorkOnFocus() async throws {
        let model = ReaderModel()
        model.openSample()
        var continuations: [CheckedContinuation<String, Never>] = []
        let engine = ImmersiveEngine(readBlocks: { _, _ in
            [ImmersiveBlock(id: 0, text: "first", bounds: nil)]
        }, translate: { _, _, _, _, _, _ in
            await withCheckedContinuation { continuations.append($0) }
        })
        engine.focus(model: model, visible: [0], providers: [.google], prefetch: false)
        try await waitForReadingState { continuations.count == 1 }
        try #require(continuations.count == 1)
        engine.stop()
        #expect(engine.pages.isEmpty)
        #expect(engine.progress.isEmpty)
        continuations.removeFirst().resume(returning: "old")
        await Task.yield()
        #expect(engine.pages.isEmpty)
        engine.focus(model: model, visible: [0], providers: [.google], prefetch: false)
        try await waitForReadingState { continuations.count == 1 }
        try #require(continuations.count == 1)
        continuations.removeFirst().resume(returning: "new")
        try await waitForReadingState { engine.pages[0]?.first?.translation != nil }
        #expect(engine.pages[0]?.first?.translation == "new")
    }

    @Test func pageChangesCancelOldWorkAndUseTheCurrentPageFirst() async throws {
        let model = ReaderModel()
        model.openSample()
        var sent: [String] = []
        var continuations: [CheckedContinuation<String, Never>] = []
        let engine = ImmersiveEngine(readBlocks: { page, _ in
            let index = model.document!.index(for: page)
            return [ImmersiveBlock(id: 0, text: "page \(index)", bounds: nil)]
        }, translate: { text, _, _, _, _, _ in
            sent.append(text)
            return await withCheckedContinuation { continuations.append($0) }
        })
        engine.focus(model: model, visible: [0], providers: [.google], prefetch: false)
        try await waitForReadingState { continuations.count == 1 }
        engine.focus(model: model, visible: [2, 1], providers: [.google], prefetch: false)
        try #require(continuations.count == 1)
        continuations.removeFirst().resume(returning: "stale")
        try await waitForReadingState { sent.count >= 2 }
        try #require(sent == ["page 0", "page 2"])
        #expect(!engine.pages.keys.contains(0))
        continuations.removeFirst().resume(returning: "current")
        try await waitForReadingState { sent.count >= 3 }
        #expect(engine.pages[2]?.first?.translation == "current")
        try #require(sent == ["page 0", "page 2", "page 1"])
        continuations.removeFirst().resume(returning: "neighbor")
        engine.stop()
    }

    @Test func idleProviderPrefetchesAndPromotesItsInFlightRequest() async throws {
        let model = ReaderModel()
        model.openSample()
        var calls: [(String, TranslationProvider, CheckedContinuation<String, Never>)] = []
        let engine = ImmersiveEngine(readBlocks: { page, _ in
            let index = model.document!.index(for: page)
            return [ImmersiveBlock(id: 0, text: "page \(index)", bounds: nil)]
        }, translate: { text, provider, _, _, _, _ in
            await withCheckedContinuation { calls.append((text, provider, $0)) }
        })
        engine.focus(model: model, visible: [0], providers: [.google, .bing], prefetch: true)
        try await waitForReadingState { calls.count >= 2 }
        try #require(calls.map { $0.0 } == ["page 0", "page 1"])
        #expect(!engine.prefetchProgress.isEmpty)
        #expect(calls[0].1 != calls[1].1)
        engine.focus(model: model, visible: [1], providers: [.google, .bing], prefetch: false)
        #expect(engine.prefetchProgress.isEmpty)
        calls[1].2.resume(returning: "next")
        calls[0].2.resume(returning: "old")
        try await waitForReadingState { engine.pages[1]?.first?.translation != nil }
        #expect(engine.pages[1]?.first?.translation == "next")
        #expect(calls.count == 2)
    }

    @Test func changedSettingsInvalidateCachedTranslations() async throws {
        let model = ReaderModel(translationProvider: .google)
        model.openSample()
        var settingsSeen: [TranslationSettings] = []
        let engine = ImmersiveEngine(readBlocks: { _, _ in
            [ImmersiveBlock(id: 0, text: "source", bounds: nil)]
        }, translate: { _, _, settings, _, _, _ in
            settingsSeen.append(settings)
            return settings.endpoint.isEmpty ? "first" : "second"
        })
        engine.focus(model: model, visible: [0], providers: [.google], prefetch: false)
        try await waitForReadingState { settingsSeen.count >= 1 }
        #expect(engine.pages[0]?.first?.translation == "first")
        let settings = TranslationSettings(endpoint: "https://example.org")
        model.setTranslationSettings(settings)
        engine.focus(model: model, visible: [0], providers: [.google], prefetch: false)
        try await waitForReadingState { settingsSeen.count >= 2 }
        #expect(engine.pages[0]?.first?.translation == "second")
        #expect(settingsSeen == [.init(), settings])
    }

    @Test func retainsRequestsForPagesThatRemainVisible() async throws {
        let model = ReaderModel()
        model.openSample()
        var calls: [(String, CheckedContinuation<String, Never>)] = []
        let engine = ImmersiveEngine(readBlocks: { page, _ in
            let index = model.document!.index(for: page)
            return [ImmersiveBlock(id: 0, text: "page \(index)", bounds: nil)]
        }, translate: { text, _, _, _, _, _ in
            await withCheckedContinuation { calls.append((text, $0)) }
        })
        engine.focus(model: model, visible: [0, 1], providers: [.google, .bing], prefetch: false)
        try await waitForReadingState { calls.count >= 2 }
        try #require(calls.count == 2)
        engine.focus(model: model, visible: [1, 0], providers: [.google, .bing], prefetch: false)
        calls[0].1.resume(returning: "first")
        calls[1].1.resume(returning: "second")
        try await waitForReadingState { engine.pages[0]?.first?.translation != nil && engine.pages[1]?.first?.translation != nil }
        #expect(calls.count == 2)
        #expect(engine.pages[0]?.first?.translation == "first")
        #expect(engine.pages[1]?.first?.translation == "second")
    }

    @Test func usesWindowsPageLimitsForBothProviders() async throws {
        let model = ReaderModel()
        model.openSample()
        var limitSeen = 0
        let engine = ImmersiveEngine(readBlocks: { _, limit in
            limitSeen = limit
            return []
        }, translate: { _, _, _, _, _, _ in "unused" })
        engine.focus(model: model, visible: [0], providers: [.baidu, .niuTrans], prefetch: false)
        try await waitForReadingState { limitSeen > 0 }
        #expect(limitSeen == 1_666)
    }
}
