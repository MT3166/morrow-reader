import Foundation
import Testing
@testable import MorrowReader

struct TranslationAPITests {
    private let text = "A + B & C?"

    @Test func googleUsesTheScriptsFormAndEscapesLiteralPlusSigns() throws {
        let request = try TranslationAPI.request(for: text, using: .google)
        #expect(request.url?.absoluteString == "https://translate.googleapis.com/translate_a/t?client=gtx&dt=t&sl=auto&tl=zh-CN")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded; charset=UTF-8")
        #expect(String(decoding: try #require(request.httpBody), as: UTF8.self) == "q=A%20%2B%20B%20%26%20C%3F")
    }

    @Test func bingUsesTheScriptsEdgeEndpointAndPlainStringArray() throws {
        let request = try TranslationAPI.request(for: text, using: .bing)
        #expect(request.url?.absoluteString == "https://edge.microsoft.com/translate/translatetext?to=zh-Hans&isEnterpriseClient=false")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Ocp-Apim-Subscription-Key") == nil)
        let payload = try #require(request.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: payload) as? [String])
        #expect(body == [text])
    }

    @Test func bilibiliUsesItsOfficialTranslationModelWithoutAnAPIKey() throws {
        let request = try TranslationAPI.request(for: text, using: .bilibili)
        #expect(request.url?.absoluteString == "https://index-translate.bilibili.com/v1/chat/completions")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Index-Translate-Client/1.0")
        let payload = try #require(request.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        #expect(body["model"] as? String == "Index-Translate-35B-A3B")
        #expect(body["stream"] as? Bool == true)
        #expect(request.timeoutInterval == 120)
        #expect((body["messages"] as? [[String: String]])?.first?["content"]?.hasSuffix("\n\n\(text)") == true)
        #expect((body["chat_template_kwargs"] as? [String: Bool])?["enable_thinking"] == false)
    }

    @Test func bilibiliStreamingRejectsTruncationAndRemovesReasoning() throws {
        let parser = try SharedTranslation.BilibiliStream()
        let hidden = #"data: {"choices":[{"delta":{"content":"<think>hidden"}}]}"#
        let visible = #"data: {"choices":[{"delta":{"content":"</think>译文"}}]}"#
        let first = try parser.push(hidden + "\n\n")
        #expect(first.partial == nil)
        let preview = try parser.push(visible + "\r\n\r\n")
        #expect(preview.partial == "译文")
        let end = try parser.push("", final: true)
        #expect(end.error == .interrupted)
        #expect(end.partial == "译文")
        let data = Data((hidden + "\n\n" + visible + "\n\ndata: [DONE]\n\n").utf8)
        #expect(try TranslationAPI.result(from: data, status: 200, provider: .bilibili) == "译文")
        #expect(throws: TranslationAPI.Failure.gatewayTimeout) {
            try TranslationAPI.result(from: Data(), status: 504, provider: .bilibili)
        }
    }

    @Test func readsTheTranslationFromEachProvider() throws {
        let google = Data(#"[["读者打开了书。","en"]]"#.utf8)
        let bing = Data(#"[{"translations":[{"text":"读者打开了书。","to":"zh-Hans"}]}]"#.utf8)
        let bilibili = Data(#"{"choices":[{"message":{"content":"读者打开了书。"},"finish_reason":"stop"}]}"#.utf8)
        #expect(try TranslationAPI.result(from: google, status: 200, provider: .google) == "读者打开了书。")
        #expect(try TranslationAPI.result(from: Data(#"["你好。"]"#.utf8), status: 200, provider: .google) == "你好。")
        #expect(try TranslationAPI.result(from: bing, status: 200, provider: .bing) == "读者打开了书。")
        #expect(try TranslationAPI.result(from: bilibili, status: 200, provider: .bilibili) == "读者打开了书。")
    }

    @Test func recognizesRateLimitsAndRejectsTruncatedOrEmptyTranslations() {
        #expect(throws: TranslationAPI.Failure.rateLimit) {
            try TranslationAPI.result(from: Data(), status: 429, provider: .bilibili)
        }
        let truncated = Data(#"{"choices":[{"message":{"content":"未译完"},"finish_reason":"length"}]}"#.utf8)
        #expect(throws: TranslationAPI.Failure.tooLong) {
            try TranslationAPI.result(from: truncated, status: 200, provider: .bilibili)
        }
        #expect(throws: TranslationAPI.Failure.invalidResponse) {
            try TranslationAPI.result(from: Data(#"[[" ","en"]]"#.utf8), status: 200, provider: .google)
        }
    }

    @Test func boundsSelectionsBeforeSending() {
        #expect(throws: TranslationAPI.Failure.tooLong) {
            try TranslationAPI.request(for: String(repeating: "語", count: 1_801), using: .bing)
        }
        #expect(throws: TranslationAPI.Failure.tooLong) {
            try TranslationAPI.request(for: String(repeating: "語", count: 4_001), using: .bilibili)
        }
    }
}
