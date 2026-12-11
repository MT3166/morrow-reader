import Foundation
import NaturalLanguage

extension TranslationAPI {
    static func sourceLanguage(in text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage else { return nil }
        return switch language {
        case .simplifiedChinese: "zh"
        case .traditionalChinese: "zh-Hant"
        default: language.rawValue
        }
    }
}

enum TranslationAPI {
    enum Failure: String, Error, Decodable {
        case tooLong, blocked, rateLimit, invalidResponse, unavailable
        case missingConfiguration, invalidEndpoint, invalidCredentials, authentication, unsupportedLanguage, signInRequired
    }

    static func request(for text: String, using provider: TranslationProvider,
                        settings: TranslationSettings = .init(), direction: TranslationDirection = .automaticToChinese) throws -> URLRequest {
        guard text.utf16.count <= provider.maximumLength else { throw Failure.tooLong }
        return try TranslationAdapters.request(text, provider: provider, settings: settings, direction: direction)
    }

    @MainActor
    static func translate(_ text: String, using provider: TranslationProvider,
                          settings: TranslationSettings = .init(), direction: TranslationDirection = .automaticToChinese,
                          context: String? = nil, doubaoSession: DoubaoSession = .shared) async throws -> String {
        guard text.utf16.count <= provider.maximumLength else { throw Failure.tooLong }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForResource = 55
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var source = direction.source?.rawValue ?? "auto"
        switch provider {
        case .transmart where direction.source == nil:
            let detection = try TranslationAdapters.detectionRequest(text, settings: settings)
            let data = try await fetch(detection, with: session)
            source = try TranslationResponse.detectedLanguage(in: data)
        case .caiyun:
            let recognizable = text.count < 12 && context != nil ? (context ?? text) : text
            let detected = direction.source == nil ? sourceLanguage(in: recognizable) : nil
            guard let language = try caiyunSource(detected: detected, direction: direction) else { return text }
            source = language
        default:
            break
        }
        let request = try TranslationAdapters.request(text, provider: provider, settings: settings, source: source, direction: direction)
        if provider.requiresSignIn {
            let signed = try await doubaoSession.authenticate(request)
            do {
                let data = try await fetch(signed.request, with: session)
                return try TranslationResponse.text(from: data, provider: provider)
            } catch Failure.authentication {
                doubaoSession.reject(signed.identity)
                throw Failure.signInRequired
            }
        }
        let data = try await fetch(request, with: session)
        return try TranslationResponse.text(from: data, provider: provider)
    }

    static func caiyunSource(detected: String?, direction: TranslationDirection) throws -> String? {
        guard let source = direction.source?.rawValue ?? detected else { throw Failure.unsupportedLanguage }
        if source == direction.target.rawValue { return nil }
        let supportedSources = direction.target == .english ? ["zh", "zh-Hant"] :
            ["zh-Hant", "en", "ja", "ko", "de", "es", "fr", "it", "pt", "ru", "tr", "vi"]
        guard supportedSources.contains(source) else { throw Failure.unsupportedLanguage }
        return source
    }

    private static func fetch(_ request: URLRequest, with session: URLSession) async throws -> Data {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        try checkStatus(http.statusCode)
        let maximumSize = 2 * 1024 * 1024
        guard response.expectedContentLength <= maximumSize else { throw Failure.invalidResponse }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximumSize else { throw Failure.invalidResponse }
            data.append(byte)
        }
        return data
    }

    static func result(from data: Data, status: Int, provider: TranslationProvider) throws -> String {
        try checkStatus(status)
        return try TranslationResponse.text(from: data, provider: provider)
    }

    private static func checkStatus(_ status: Int) throws {
        switch status {
        case 200..<300: break
        case 401, 403: throw Failure.authentication
        case 412: throw Failure.blocked
        case 413: throw Failure.tooLong
        case 429, 456: throw Failure.rateLimit
        default: throw Failure.unavailable
        }
    }

    static func message(for error: Error, provider: TranslationProvider) -> String {
        switch error {
        case Failure.tooLong: "选区太长，请少选一些文字。"
        case Failure.blocked: "\(provider.name)拒绝了请求。请重试或切换服务。"
        case Failure.rateLimit: "\(provider.name)已达请求频率或配额上限。请稍后重试。"
        case Failure.invalidResponse: "\(provider.name)没有返回可用的译文。"
        case Failure.missingConfiguration: "请先完成\(provider.name)的服务配置。"
        case Failure.invalidEndpoint: "服务地址无效。请输入 HTTPS 地址或本机 HTTP 地址。"
        case Failure.invalidCredentials: "请检查密钥、模型名称或区域的格式。"
        case Failure.authentication: "\(provider.name)未通过认证。请检查密钥或更新登录会话。"
        case Failure.signInRequired: "请登录豆包。会话过期时需重新登录。"
        case Failure.unsupportedLanguage: "\(provider.name)不支持或无法识别当前语言。"
        case let error as URLError where error.code == .notConnectedToInternet: "无法连接网络，请检查网络后重试。"
        case let error as URLError where error.code == .timedOut: "翻译请求超时，请重试。"
        default: "\(provider.name)暂时不可用，请重试或切换服务。"
        }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
