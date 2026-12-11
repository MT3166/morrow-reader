import Foundation
import Testing
@testable import MorrowReader

struct ProviderCatalogTests {
    @Test func catalogCoversTheBuiltinsAndTemplatesFromTheScript() {
        #expect(TranslationProvider.allCases.count == 36)
        #expect(Set(TranslationProvider.allCases.map { $0.details.interface }).count == 22)
        #expect(TranslationProvider.allCases.filter { $0.details.builtIn }.count == 7)
    }

    @Test func googleBrowserRequiresAnExplicitKey() throws {
        #expect(throws: TranslationAPI.Failure.missingConfiguration) {
            try TranslationAdapters.request("Hello", provider: .googleBrowser)
        }
        let request = try TranslationAdapters.request("Hello", provider: .googleBrowser, settings: .init(secret: "fixture"))
        #expect(request.url?.host() == "translate-pa.googleapis.com")
        #expect(request.value(forHTTPHeaderField: "X-Goog-Api-Key") == "fixture")
        let data = try #require(request.httpBody)
        #expect(String(decoding: data, as: UTF8.self) == #"[[["Hello"],"auto","zh-CN"],"te_lib"]"#)
    }

    @Test func doubaoVariantsUseSignInAndKeepCookiesOutOfManualSettings() throws {
        for (provider, service): (TranslationProvider, String) in [(.doubao, "1"), (.doubaoVolc, "0"), (.doubaoMicrosoft, "3")] {
            #expect(provider.requiresSignIn)
            #expect(!provider.isConfigurable)
            #expect(!provider.requiresSecret)
            let unsigned = try TranslationAdapters.request("Hello", provider: provider)
            let request = try TranslationAdapters.request("Hello", provider: provider, settings: .init(secret: "sessionid=fixture"))
            #expect(request.url?.host() == "www.doubao.com")
            #expect(unsigned.value(forHTTPHeaderField: "Cookie") == nil)
            #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
            let data = try #require(request.httpBody)
            let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(body["translate_service"] as? String == service)
        }
        #expect(throws: TranslationAPI.Failure.invalidEndpoint) {
            try TranslationAdapters.request("Hello", provider: .doubao, settings: .init(endpoint: "https://other.example", secret: "sessionid=fixture"))
        }
    }

    @Test func baiduAndYoudaoUseTheirDocumentedSignatures() throws {
        let settings = TranslationSettings(account: "app", secret: "key")
        let time = Date(timeIntervalSince1970: 1_700_000_000)
        let baidu = try TranslationAdapters.request("Hello", provider: .baidu, settings: settings, now: time, salt: "nonce")
        let query = try #require(baidu.url?.query())
        #expect(query.contains("sign=1324ddfb84575e9f910195a2e82a68a1"))
        #expect(!query.contains("key"))
        let youdao = try TranslationAdapters.request("Hello", provider: .youdao, settings: settings, now: time, salt: "nonce")
        let data = try #require(youdao.httpBody)
        #expect(String(decoding: data, as: UTF8.self).contains("sign=83fed7f3ac9259b2f8c34a16b37b1b0f70190201077f2fdf19c4de81d4bc6361"))
    }

    @Test func parsesStreamedYoudaoAndDoubaoResultsAndClassifiesExpiredSessions() throws {
        let youdao = Data("data: {\"code\":\"0\",\"successful\":true,\"data\":{\"transFull\":\"你好\"}}\n\ndata: [DONE]\n\n".utf8)
        let doubao = Data("event: json\r\ndata: {\"code\":0,\"data\":{\"items\":[{\"index\":0,\"res\":\"你好\"}]}}\r\n\r\nevent: done\r\n\r\n".utf8)
        #expect(try TranslationAPI.result(from: youdao, status: 200, provider: .youdaoAI) == "你好")
        #expect(try TranslationAPI.result(from: doubao, status: 200, provider: .doubao) == "你好")
        #expect(throws: TranslationAPI.Failure.authentication) {
            try TranslationAPI.result(from: Data(#"{"code":710012001}"#.utf8), status: 200, provider: .doubao)
        }
        let rejected = youdao + Data("data: {\"code\":\"0\",\"successful\":false}\n\n".utf8)
        #expect(throws: TranslationAPI.Failure.invalidResponse) {
            try TranslationAPI.result(from: rejected, status: 200, provider: .youdaoAI)
        }
    }

    @Test func baiduPreservesPlusSignsThroughQueryDecoding() throws {
        let request = try TranslationAdapters.request("A+B", provider: .baidu, settings: .init(account: "app", secret: "key"))
        #expect(request.url?.absoluteString.contains("q=A%2BB") == true)
    }

    @Test func buildsAndDecodesEveryProviderTemplate() throws {
        let fixtures: [ProviderDetails.Interface: String] = [
            .googleWeb: #"[["你好","en"]]"#,
            .googleBrowser: #"[[["你好","en"]]]"#,
            .edge: #"[{"translations":[{"text":"你好"}]}]"#,
            .doubaoWeb: #"{"code":0,"data":{"items":[{"index":0,"res":"你好"}]}}"#,
            .chat: #"{"choices":[{"message":{"content":"你好"}}]}"#,
            .responses: #"{"output":[{"type":"message","content":[{"type":"output_text","text":"你好"}]}]}"#,
            .gemini: #"{"candidates":[{"content":{"parts":[{"thought":true,"text":"ignore"},{"text":"你好"}]}}]}"#,
            .anthropic: #"{"content":[{"type":"text","text":"你好"}]}"#,
            .azureChat: #"{"choices":[{"message":{"content":"你好"}}]}"#,
            .qwenMT: #"{"choices":[{"message":{"content":"你好"}}]}"#,
            .hyMT: #"{"choices":[{"message":{"content":"你好"}}]}"#,
            .deepL: #"{"translations":[{"text":"你好"}]}"#,
            .deepLX: #"{"code":200,"data":"你好"}"#,
            .transmart: #"{"header":{"ret_code":"succ"},"auto_translation":["你好"]}"#,
            .caiyun: #"{"rc":0,"target":["你好"]}"#,
            .googleCloud: #"{"data":{"translations":[{"translatedText":"你好"}]}}"#,
            .niuTrans: #"{"tgt_text":"你好"}"#,
            .baidu: #"{"trans_result":[{"dst":"你好"}]}"#,
            .tencent: #"{"Response":{"TargetTextList":["你好"]}}"#,
            .youdao: #"{"errorCode":"0","translation":["你好"]}"#,
            .youdaoAI: #"{"code":"0","successful":true,"data":{"transFull":"你好"}}"#,
            .azureTranslator: #"[{"translations":[{"text":"你好"}]}]"#
        ]

        for provider in TranslationProvider.allCases {
            let settings = TranslationSettings(endpoint: provider.details.endpoint.isEmpty ? "https://fixture.example" : "",
                                               model: provider.usesModel ? "fixture-model" : "", account: "fixture-id", secret: "fixture-key")
            let request = try TranslationAdapters.request("Hello", provider: provider, settings: settings, source: "en")
            #expect(request.url?.scheme == "https", "\(provider.rawValue)")
            let fixture = try #require(fixtures[provider.details.interface])
            #expect(try TranslationAPI.result(from: Data(fixture.utf8), status: 200, provider: provider) == "你好", "\(provider.rawValue)")
        }
    }

    @Test func tencentSignsTheSamePayloadItSends() throws {
        let request = try TranslationAdapters.request("Hello", provider: .tencent,
            settings: .init(account: "app", secret: "key", region: "ap-shanghai"), now: Date(timeIntervalSince1970: 1_700_000_000))
        #expect(request.value(forHTTPHeaderField: "X-TC-Region") == "ap-shanghai")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "TC3-HMAC-SHA256 Credential=app/2023-11-14/tmt/tc3_request, SignedHeaders=content-type;host, Signature=d00abd8657130d37cd6ee4f85d2fe8c4c315e9c6be34372bfc5782800452b69a")
    }

    @Test func azureSupportsBothDeploymentAndV1Endpoints() throws {
        let first = try TranslationAdapters.request("Hello", provider: .azureOpenAI,
            settings: .init(endpoint: "https://fixture.openai.azure.com?api-version=2024-10-21", model: "reader", secret: "fixture"))
        #expect(first.url?.absoluteString == "https://fixture.openai.azure.com/openai/deployments/reader/chat/completions?api-version=2024-10-21")
        let second = try TranslationAdapters.request("Hello", provider: .azureOpenAI,
            settings: .init(endpoint: "https://fixture.openai.azure.com/openai/v1", model: "reader", secret: "fixture"))
        #expect(second.url?.absoluteString == "https://fixture.openai.azure.com/openai/v1/chat/completions")
        #expect(second.value(forHTTPHeaderField: "api-key") == "fixture")
    }
}
