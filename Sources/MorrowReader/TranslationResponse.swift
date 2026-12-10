import Foundation

// Cloud services use distinct envelopes, including errors delivered with HTTP 200.
enum TranslationResponse {
    typealias Failure = TranslationAPI.Failure
    private typealias Object = [String: Any]

    static func text(from data: Data, provider: TranslationProvider) throws -> String {
        if SharedTranslation.providers[provider.rawValue] != nil {
            return try SharedTranslation.text(from: data, provider: provider)
        }
        let type = provider.details.interface
        if type == .youdaoAI || type == .doubaoWeb {
            return try streamedText(data, isDoubao: type == .doubaoWeb)
        }
        let json = try? JSONSerialization.jsonObject(with: data)
        let object = json as? Object ?? [:]
        if let error = object["error"] as? Object { try reject(error["code"]) }
        let result: String?

        switch type {
        case .googleBrowser:
            let rows = (json as? [Any])?.first as? [Any]
            let item = rows?.first
            result = decodeEntities((item as? [Any])?.first as? String ?? item as? String)
        case .azureTranslator:
            let group = (json as? [Object])?.first
            result = (group?["translations"] as? [Object])?.first?["text"] as? String
        case .deepL:
            result = (object["translations"] as? [Object])?.first?["text"] as? String
        case .deepLX:
            if let code = string(object["code"]), code != "200" { try reject(code) }
            result = object["data"] as? String
        case .transmart:
            try checkTransmart(object)
            result = (object["auto_translation"] as? [String])?.first
        case .caiyun:
            if let code = string(object["rc"]), code != "0" { try reject(code) }
            result = (object["target"] as? [String])?.first
        case .googleCloud:
            let envelope = object["data"] as? Object
            result = decodeEntities((envelope?["translations"] as? [Object])?.first?["translatedText"] as? String)
        case .niuTrans:
            if let code = string(object["error_code"]), code != "0" { try reject(code) }
            result = object["tgt_text"] as? String
        case .baidu:
            if let code = string(object["error_code"]), code != "52000" { try reject(code) }
            result = (object["trans_result"] as? [Object])?.compactMap { $0["dst"] as? String }.joined(separator: "\n")
        case .tencent:
            let envelope = object["Response"] as? Object
            if let error = envelope?["Error"] as? Object { try reject(error["Code"]) }
            result = (envelope?["TargetTextList"] as? [String])?.first
        case .youdao:
            if let code = string(object["errorCode"]), code != "0" { try reject(code) }
            result = (object["translation"] as? [String])?.joined(separator: "\n")
        case .chat, .azureChat, .qwenMT, .hyMT:
            let choice = (object["choices"] as? [Object])?.first
            if choice?["finish_reason"] as? String == "length" { throw Failure.tooLong }
            result = (choice?["message"] as? Object)?["content"] as? String
        case .responses:
            if object["status"] as? String == "incomplete" { throw Failure.invalidResponse }
            let messages = (object["output"] as? [Object])?.filter { $0["type"] as? String == "message" } ?? []
            result = textParts(messages.flatMap { $0["content"] as? [Object] ?? [] }, type: "output_text")
        case .gemini:
            let candidate = (object["candidates"] as? [Object])?.first
            if candidate?["finishReason"] as? String == "MAX_TOKENS" { throw Failure.tooLong }
            let content = candidate?["content"] as? Object
            result = textParts((content?["parts"] as? [Object] ?? []).filter { $0["thought"] as? Bool != true })
        case .anthropic:
            if object["stop_reason"] as? String == "max_tokens" { throw Failure.tooLong }
            result = textParts(object["content"] as? [Object] ?? [], type: "text")
        case .googleWeb, .edge, .youdaoAI, .doubaoWeb:
            throw Failure.invalidResponse
        }
        return try nonEmpty(result)
    }

    static func detectedLanguage(in data: Data) throws -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? Object else { throw Failure.invalidResponse }
        try checkTransmart(object)
        guard let language = object["language"] as? String, language != "auto",
              language.range(of: #"^[A-Za-z][A-Za-z0-9-]{0,39}$"#, options: .regularExpression) != nil else {
            throw Failure.unsupportedLanguage
        }
        return language
    }

    private static func checkTransmart(_ object: Object) throws {
        let header = object["header"] as? Object
        if let code = header?["ret_code"] as? String, code != "succ" { try reject(code) }
    }

    private static func streamedText(_ data: Data, isDoubao: Bool) throws -> String {
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        if let object = try? JSONSerialization.jsonObject(with: data) as? Object {
            if let code = string(object["code"]), code != "0" { try reject(code) }
            return try nonEmpty(streamTranslation(object, isDoubao: isDoubao))
        }

        var translation: String?
        for event in text.components(separatedBy: "\n\n") {
            let lines = event.split(separator: "\n")
            let name = lines.first { $0.hasPrefix("event:") }?.dropFirst(6).trimmingCharacters(in: .whitespaces)
            if name == "done" { break }
            let dataLines = lines.filter { $0.hasPrefix("data:") }.map { $0.dropFirst(5).trimmingCharacters(in: .whitespaces) }
            let payloads = isDoubao ? [dataLines.joined(separator: "\n")]
                : dataLines + lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("{") }
            for payload in payloads where !payload.isEmpty && payload != "[DONE]" {
                guard let object = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? Object else { throw Failure.invalidResponse }
                if let code = string(object["code"]), code != "0" { try reject(code) }
                if name == "err" || (!isDoubao && object["successful"] as? Bool != true) { throw Failure.invalidResponse }
                if let value = streamTranslation(object, isDoubao: isDoubao) { translation = value }
            }
        }
        return try nonEmpty(translation)
    }

    private static func streamTranslation(_ object: Object, isDoubao: Bool) -> String? {
        guard let data = object["data"] as? Object else { return nil }
        if isDoubao {
            return (data["items"] as? [Object])?.first { ($0["index"] as? Int ?? 0) == 0 }?["res"] as? String
        }
        guard object["successful"] as? Bool == true else { return nil }
        return data["transFull"] as? String
    }

    private static func decodeEntities(_ text: String?) -> String? {
        let entities = [("％3C", "<"), ("％3E", ">"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"),
                        ("&#34;", "\""), ("&#38;", "&"), ("&#60;", "<"), ("&#62;", ">"), ("&#160;", " "), ("&amp;", "&")]
        return text.map { value in entities.reduce(value) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .caseInsensitive) } }
    }

    private static func textParts(_ parts: [Object], type: String? = nil) -> String {
        parts.filter { type == nil || $0["type"] as? String == type }.compactMap { $0["text"] as? String }.joined()
    }

    private static func string(_ value: Any?) -> String? {
        if let value = value as? String { return value }
        return (value as? NSNumber)?.stringValue
    }

    private static func nonEmpty(_ result: String?) throws -> String {
        guard let text = result?.trimmed, !text.isEmpty else { throw Failure.invalidResponse }
        return text
    }

    private static func reject(_ value: Any?) throws -> Never {
        let code = string(value) ?? ""
        if ["401", "403", "UNAUTHENTICATED", "PERMISSION_DENIED", "Auth-Failed", "UnauthorizedOperation", "52003", "54001",
            "58000", "90107", "101", "108", "110", "111", "112", "202", "203", "205", "206", "13003", "13004",
            "710012000", "710012001", "710022013"].contains(code) || code.hasPrefix("AuthFailure") { throw Failure.authentication }
        if ["429", "RESOURCE_EXHAUSTED", "54003", "54004", "54005", "411", "412", "13002", "13005", "RequestLimitExceeded",
            "710012007", "676010003", "710022002", "710022004"].contains(code) || code.hasPrefix("LimitExceeded") { throw Failure.rateLimit }
        throw Failure.invalidResponse
    }
}
