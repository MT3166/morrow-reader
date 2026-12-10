import CryptoKit
import Foundation

// The payloads and signatures below are for text selections. A request carries one selection.
enum TranslationAdapters {
    typealias Failure = TranslationAPI.Failure
    typealias JSON = [String: Any]
    typealias Interface = ProviderDetails.Interface

    static func endpoint(for provider: TranslationProvider, settings: TranslationSettings) throws -> URLComponents {
        guard provider.allowsEndpoint || settings.endpoint.isEmpty || settings.endpoint == provider.details.endpoint,
              var endpoint = URLComponents(string: settings.endpoint(for: provider)),
              let host = endpoint.host?.lowercased(), !host.isEmpty,
              endpoint.scheme?.lowercased() == "https" || (endpoint.scheme?.lowercased() == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(host)),
              endpoint.user == nil, endpoint.password == nil, endpoint.fragment == nil else { throw Failure.invalidEndpoint }
        if provider == .azureOpenAI {
            if let query = endpoint.queryItems {
                guard query.count == 1, query.first?.name == "api-version",
                      let version = query.first?.value, version.range(of: #"^\d{4}-\d{2}-\d{2}(-preview)?$"#, options: .regularExpression) != nil else {
                    throw Failure.invalidEndpoint
                }
            }
        } else if endpoint.query != nil {
            throw Failure.invalidEndpoint
        }
        if endpoint.path.count > 1, endpoint.path.hasSuffix("/"), provider != .deepLX { endpoint.path.removeLast() }
        return endpoint
    }

    static func validate(_ settings: TranslationSettings, for provider: TranslationProvider) throws {
        _ = try endpoint(for: provider, settings: settings)
        if provider.requiresSecret && settings.secret.isEmpty || provider.requiresAccount && settings.account.isEmpty
            || provider.usesModel && settings.model(for: provider).isEmpty { throw Failure.missingConfiguration }
        if settings.secret.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
            throw Failure.invalidCredentials
        }
        if provider.usesRegion && !settings.region.isEmpty,
           settings.region.range(of: #"^[A-Za-z0-9-]+$"#, options: .regularExpression) == nil { throw Failure.invalidCredentials }
        if provider.usesModel && settings.model(for: provider).range(of: #"^[A-Za-z0-9_./:@+-]+$"#, options: .regularExpression) == nil {
            throw Failure.invalidCredentials
        }
    }

    static func request(_ text: String, provider: TranslationProvider, settings: TranslationSettings = .init(),
                        now: Date = .now, salt: String = UUID().uuidString.lowercased(), source: String = "auto",
                        direction: TranslationDirection = .automaticToChinese) throws -> URLRequest {
        let settings = settings.trimmed
        try validate(settings, for: provider)
        var url = try endpoint(for: provider, settings: settings)
        let model = settings.model(for: provider)
        let secret = settings.secret
        let account = settings.account
        let timestamp = String(Int(now.timeIntervalSince1970.rounded(.down)))
        let type = provider.details.interface
        let inputLanguage = direction.source?.rawValue ?? source
        let target = direction.target
        let from = languageCode(inputLanguage, for: type, source: true)
        let to = languageCode(target.rawValue, for: type, source: false)
        var headers = ["Content-Type": "application/json"]
        var body: Data?
        var method = "POST"

        switch type {
        case .googleWeb:
            url.queryItems = query([("client", "gtx"), ("dt", "t"), ("sl", from), ("tl", to)])
            headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
            body = form([("q", text)])
        case .googleBrowser:
            headers["Content-Type"] = "application/json+protobuf"
            headers["X-Goog-Api-Key"] = secret
            body = try json([[[text], from, to], "te_lib"])
        case .edge:
            url.queryItems = query([("to", to), ("isEnterpriseClient", "false")] + (from == "auto" ? [] : [("from", from)]))
            body = try json([text])
        case .doubaoWeb:
            let service = provider == .doubaoVolc ? "0" : provider == .doubaoMicrosoft ? "3" : "1"
            url.queryItems = doubaoQuery
            headers["Accept"] = "text/event-stream"
            headers["Cookie"] = secret
            body = try json(["raw_text": [text], "target_lang": to, "translate_service": service])
        case .deepL:
            append("/translate", to: &url)
            headers["Authorization"] = "DeepL-Auth-Key \(secret)"
            headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
            body = form([("text", text)] + (from == "auto" ? [] : [("source_lang", from)]) + [("target_lang", to)])
        case .deepLX:
            authorize(secret, headers: &headers)
            body = try json(["text": text, "source_lang": from, "target_lang": to])
        case .transmart:
            authorize(secret, headers: &headers)
            body = try json(["header": ["fn": "auto_translation", "client_key": account], "type": "plain", "model_category": "normal",
                             "source": ["lang": from, "text_list": [text]], "target": ["lang": to]])
        case .caiyun:
            append("/translator", to: &url)
            headers["X-Authorization"] = "token \(secret)"
            body = try json(["source": [text], "trans_type": "\(from)2\(to)"])
        case .googleCloud:
            headers["X-Goog-Api-Key"] = secret
            var payload: JSON = ["q": [text], "target": to, "format": "text"]
            if from != "auto" { payload["source"] = from }
            body = try json(payload)
        case .niuTrans:
            guard text.utf8.count <= 5_000 else { throw Failure.tooLong }
            body = try json(["src_text": text, "from": from, "to": to, "apikey": secret])
        case .baidu:
            guard text.utf8.count <= 6_000 else { throw Failure.tooLong }
            let signature = Insecure.MD5.hash(data: Data((account + text + salt + secret).utf8)).hexadecimal
            let fields = [("from", from), ("to", to), ("q", text), ("salt", salt), ("appid", account), ("sign", signature)]
            url.percentEncodedQuery = String(decoding: form(fields), as: UTF8.self)
            method = "GET"
        case .tencent:
            guard url.path.isEmpty || url.path == "/" else { throw Failure.invalidEndpoint }
            url.path = "/"
            let payload = try json(["ProjectId": 0, "Source": from, "SourceTextList": [text], "Target": to])
            let host = (url.host ?? "") + (url.port.map { ":\($0)" } ?? "")
            headers.merge(tencentHeaders(payload: payload, host: host, account: account,
                                         secret: secret, timestamp: timestamp, now: now)) { _, new in new }
            headers["X-TC-Region"] = settings.region.isEmpty ? "ap-beijing" : settings.region
            body = payload
        case .youdao, .youdaoAI:
            let units = Array(text.utf16)
            let input = units.count > 20 ? String(decoding: units.prefix(10), as: UTF16.self) + String(units.count)
                + String(decoding: units.suffix(10), as: UTF16.self) : text
            let signature = SHA256.hash(data: Data((account + input + salt + timestamp + secret).utf8)).hexadecimal
            var fields = [(type == .youdaoAI ? "i" : "q", text), ("from", from), ("to", to),
                          ("appKey", account), ("salt", salt), ("curtime", timestamp), ("signType", "v3"), ("sign", signature)]
            if type == .youdaoAI {
                fields += [("streamType", "full"), ("handleOption", "0")]
                headers["Accept"] = "text/event-stream"
            }
            headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
            body = form(fields)
        case .azureTranslator:
            append("/translate", to: &url)
            url.queryItems = query([("api-version", "3.0"), ("to", to)] + (from == "auto" ? [] : [("from", from)]))
            headers["Ocp-Apim-Subscription-Key"] = secret
            headers["Ocp-Apim-Subscription-Region"] = settings.region.isEmpty ? "eastasia" : settings.region
            body = try json([["text": text]])
        case .chat, .responses, .gemini, .anthropic, .azureChat, .qwenMT, .hyMT:
            body = try modelBody(text, direction: direction, provider: provider, model: model, secret: secret, url: &url, headers: &headers)
        }

        guard let address = url.url else { throw Failure.invalidEndpoint }
        var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 40)
        request.httpMethod = method
        request.httpBody = body
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }

    private static func languageCode(_ language: String, for type: Interface, source: Bool) -> String {
        switch (type, language) {
        case (.googleWeb, "zh"), (.googleBrowser, "zh"), (.googleCloud, "zh"): "zh-CN"
        case (.edge, "zh"), (.azureTranslator, "zh"): "zh-Hans"
        case (.deepL, "zh"): source ? "ZH" : "ZH-HANS"
        case (.deepLX, "zh"): "ZH"
        case (.deepL, "en"), (.deepLX, "en"): "EN"
        case (.youdao, "zh"), (.youdaoAI, "zh"): "zh-CHS"
        default: language
        }
    }

    static func detectionRequest(_ text: String, settings: TranslationSettings) throws -> URLRequest {
        var request = try self.request(text, provider: .transmart, settings: settings)
        request.httpBody = try json(["header": ["fn": "text_analysis", "client_key": settings.account],
                                     "type": "plain", "text": text, "normalize": ["merge_broken_line": false]])
        return request
    }

    private static func modelBody(_ text: String, direction: TranslationDirection, provider: TranslationProvider, model: String, secret: String,
                                  url: inout URLComponents, headers: inout [String: String]) throws -> Data {
        let prompt = "请将以下\(direction.source?.title ?? "")文本翻译为\(direction.target.title)，保留术语和原有格式，仅输出译文。\n\n\(text)"
        let messages = [["role": "user", "content": prompt]]
        switch provider.details.interface {
        case .responses:
            append("/responses", to: &url)
            authorize(secret, headers: &headers)
            return try json(["model": model, "input": prompt])
        case .gemini:
            append("/v1beta", to: &url)
            url.path += "/models/\(model.hasPrefix("models/") ? String(model.dropFirst(7)) : model):generateContent"
            headers["X-Goog-Api-Key"] = secret
            return try json(["contents": [["role": "user", "parts": [["text": prompt]]]]])
        case .anthropic:
            append("/v1", to: &url)
            append("/messages", to: &url)
            headers["x-api-key"] = secret
            headers["anthropic-version"] = "2023-06-01"
            return try json(["model": model, "messages": messages, "max_tokens": 4096, "stream": false])
        case .azureChat:
            headers["api-key"] = secret
            if url.path.hasSuffix("/openai/v1") {
                guard url.queryItems == nil else { throw Failure.invalidEndpoint }
                append("/chat/completions", to: &url)
                return try json(["model": model, "messages": messages, "stream": false])
            }
            guard url.path.isEmpty || url.path == "/" || url.path.hasSuffix("/openai"), !model.contains("/") else { throw Failure.invalidEndpoint }
            append("/openai", to: &url)
            url.path += "/deployments/\(model)/chat/completions"
            if url.queryItems == nil { url.queryItems = query([("api-version", "2024-10-21")]) }
            return try json(["messages": messages, "stream": false])
        case .qwenMT:
            append("/chat/completions", to: &url)
            authorize(secret, headers: &headers)
            return try json(["model": model, "stream": false, "messages": [["role": "user", "content": text]],
                             "translation_options": ["source_lang": direction.source?.qwenName ?? "auto", "target_lang": direction.target.qwenName]])
        default:
            append("/chat/completions", to: &url)
            authorize(secret, headers: &headers)
            var payload: JSON = ["model": model, "messages": messages, "stream": false]
            if provider == .bilibili {
                headers["User-Agent"] = "Index-Translate-Client/1.0"
                payload["temperature"] = 0
                payload["max_tokens"] = 4096
                payload["chat_template_kwargs"] = ["enable_thinking": false]
            }
            return try json(payload)
        }
    }

    private static func authorize(_ secret: String, headers: inout [String: String]) {
        if !secret.isEmpty { headers["Authorization"] = "Bearer \(secret)" }
    }

    private static func append(_ path: String, to url: inout URLComponents) {
        if url.path.hasSuffix(path) { return }
        url.path = (url.path == "/" ? "" : url.path) + path
    }

    private static func form(_ fields: [(String, String)]) -> Data {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let pairs = fields.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
        return Data(pairs.joined(separator: "&").utf8)
    }

    private static func json(_ object: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    private static func query(_ pairs: [(String, String)]) -> [URLQueryItem] {
        pairs.map { URLQueryItem(name: $0.0, value: $0.1) }
    }

    private static let doubaoQuery: [URLQueryItem] = {
        let device = (0..<18).map { _ in String(Int.random(in: 0...9)) }.joined()
        return query([("language", "zh"), ("browser_language", "zh-CN"), ("device_platform", "web"),
                      ("aid", "586864"), ("real_aid", "586864"), ("pkg_type", "release_version"), ("device_id", "0"),
                      ("tea_uuid", device), ("web_id", device), ("is_new_user", "0"), ("region", ""), ("sys_region", ""),
                      ("use-olympus-account", "1"), ("samantha_web", "1"), ("version", "1.38.0"),
                      ("version_code", "20800"), ("pc_version", "1.38.0"), ("web_tab_id", UUID().uuidString.lowercased())])
    }()

    private static func tencentHeaders(payload: Data, host: String, account: String, secret: String, timestamp: String,
                                       now: Date) -> [String: String] {
        let day = String(ISO8601DateFormatter().string(from: now).prefix(10))
        let scope = "\(day)/tmt/tc3_request"
        let contentType = "application/json; charset=utf-8"
        let canonical = "POST\n/\n\ncontent-type:\(contentType)\nhost:\(host)\n\ncontent-type;host\n\(SHA256.hash(data: payload).hexadecimal)"
        let signed = "TC3-HMAC-SHA256\n\(timestamp)\n\(scope)\n\(SHA256.hash(data: Data(canonical.utf8)).hexadecimal)"
        func hmac(_ message: String, _ key: Data) -> Data {
            Data(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: key)))
        }
        let key = hmac("tc3_request", hmac("tmt", hmac(day, Data(("TC3" + secret).utf8))))
        let signature = hmac(signed, key).hexadecimal
        return ["Content-Type": contentType, "X-TC-Action": "TextTranslateBatch", "X-TC-Version": "2018-03-21",
                "X-TC-Timestamp": timestamp,
                "Authorization": "TC3-HMAC-SHA256 Credential=\(account)/\(scope), SignedHeaders=content-type;host, Signature=\(signature)"]
    }
}

private extension Sequence where Element == UInt8 {
    var hexadecimal: String { map { String(format: "%02x", $0) }.joined() }
}
