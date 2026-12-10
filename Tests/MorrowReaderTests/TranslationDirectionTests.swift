import Foundation
import Testing
@testable import MorrowReader

struct TranslationDirectionTests {
    @Test func sendsBothLanguageParametersToGoogleAndBing() throws {
        for (provider, from, to, chinese) in [
            (TranslationProvider.google, "sl", "tl", "zh-CN"),
            (.bing, "from", "to", "zh-Hans")
        ] {
            let request = try TranslationAPI.request(for: "你好", using: provider, direction: .chineseToEnglish)
            let url = try #require(request.url)
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            #expect(items?.first { $0.name == from }?.value == chinese)
            #expect(items?.first { $0.name == to }?.value == "en")
        }
    }

    @Test func sendsEnglishTargetToEveryProviderAndSpecifiesSourceInModelPrompts() throws {
        for provider in TranslationProvider.allCases {
            let settings = TranslationSettings(endpoint: provider.details.endpoint.isEmpty ? "https://fixture.example" : "",
                                               model: provider.usesModel ? "fixture-model" : "", account: "app", secret: "key")
            let request = try TranslationAPI.request(for: "白纸", using: provider, settings: settings, direction: .chineseToEnglish)
            let url = try #require(request.url)
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            let query = url.query() ?? ""
            let expected: String = switch provider.details.interface {
            case .googleWeb: "sl=zh-CN&tl=en"
            case .edge: "to=en"
            case .azureTranslator: "to=en"
            case .googleBrowser: "\"zh-CN\",\"en\""
            case .doubaoWeb: "\"target_lang\":\"en\""
            case .deepL: "source_lang=ZH&target_lang=EN"
            case .deepLX: "\"target_lang\":\"EN\""
            case .transmart: "\"target\":{\"lang\":\"en\"}"
            case .caiyun: "\"trans_type\":\"zh2en\""
            case .googleCloud: "\"target\":\"en\""
            case .niuTrans: "\"to\":\"en\""
            case .baidu, .youdao, .youdaoAI: "to=en"
            case .tencent: "\"Target\":\"en\""
            case .qwenMT: "\"source_lang\":\"Chinese\",\"target_lang\":\"English\""
            default: "请将以下简体中文文本翻译为英语"
            }
            #expect((body + query).contains(expected), "\(provider.rawValue)")
        }
    }

    @Test func caiyunResolvesAutomaticChineseToEnglishAndSkipsIdenticalLanguages() throws {
        #expect(try TranslationAPI.caiyunSource(detected: "zh", direction: .automaticToEnglish) == "zh")
        #expect(try TranslationAPI.caiyunSource(detected: "en", direction: .automaticToEnglish) == nil)
        #expect(try TranslationAPI.caiyunSource(detected: "ja", direction: .automaticToChinese) == "ja")
        #expect(throws: TranslationAPI.Failure.unsupportedLanguage) {
            try TranslationAPI.caiyunSource(detected: "ja", direction: .automaticToEnglish)
        }
    }

    @MainActor @Test func switchesDirectionForCurrentSelectionAndPersistsItAcrossWorkspaces() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let workspace = ReaderWorkspace(approvedProviders: [.bilibili], recentDefaults: defaults)
        workspace.openSample()
        let reader = workspace.activeReader
        reader.select("白纸", page: 1)
        let old = try #require(reader.request)
        #expect(old.direction == .automaticToChinese)
        workspace.setTranslationDirection(.chineseToEnglish)
        let current = try #require(reader.request)
        #expect(current.id != old.id)
        #expect(current.direction == .chineseToEnglish)
        #expect(current.selection == old.selection)
        reader.resolve("旧译文", for: old.id)
        #expect(reader.translation == .loading)

        let restarted = ReaderWorkspace(recentDefaults: defaults)
        restarted.openSample()
        #expect(restarted.activeReader.translationDirection == .chineseToEnglish)
        #expect(restarted.activeReader.translation == .idle)
    }
}
