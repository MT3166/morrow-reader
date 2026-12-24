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
        case interrupted, gatewayTimeout, busy, modelUnavailable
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
                          context: String? = nil, doubaoSession: DoubaoSession = .shared,
                          onProgress: @escaping @MainActor @Sendable (String) -> Void = { _ in }) async throws -> String {
        guard text.utf16.count <= provider.maximumLength else { throw Failure.tooLong }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForResource = provider == .bilibili ? 120 : 55
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var source = direction.source?.rawValue ?? "auto"
        switch provider {
        case .bilibili:
            return try await translateBilibili(text, settings: settings, direction: direction,
                                               session: session, onProgress: onProgress)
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

    private static func translateBilibili(_ text: String, settings: TranslationSettings, direction: TranslationDirection,
                                           session: URLSession, onProgress: @MainActor @Sendable (String) -> Void) async throws -> String {
        var queue = try SharedTranslation.splitBilibili(text).map { (part: $0, retry: true) }
        guard !queue.isEmpty else { throw Failure.invalidResponse }
        var completed: [String] = []
        while !queue.isEmpty {
            try Task.checkCancellation()
            let (part, retry) = queue.removeFirst()
            let request = try self.request(for: part, using: .bilibili, settings: settings, direction: direction)
            let prefix = completed.isEmpty ? "" : completed.joined(separator: "\n") + "\n"
            do {
                let value = try await readBilibili(request, session: session) { onProgress(prefix + $0) }
                completed.append(value)
                if !queue.isEmpty { await onProgress(prefix + value) }
            } catch Failure.gatewayTimeout where retry && part.utf16.count > 80 {
                let parts = try SharedTranslation.splitBilibili(part, limit: (part.utf16.count + 1) / 2)
                queue.insert(contentsOf: parts.map { (part: $0, retry: false) }, at: 0)
            } catch Failure.busy where retry {
                try await Task.sleep(for: .milliseconds(800))
                queue.insert((part, false), at: 0)
            }
        }
        return completed.joined(separator: "\n")
    }

    private static func readBilibili(_ request: URLRequest, session: URLSession,
                                     onProgress: @MainActor @Sendable (String) -> Void) async throws -> String {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        try checkStatus(http.statusCode, provider: .bilibili)
        let limit = 2 * 1024 * 1024
        guard response.expectedContentLength <= limit else { throw Failure.invalidResponse }
        let parser = try SharedTranslation.BilibiliStream()
        var line = Data()
        var count = 0
        var partial = ""
        var nextUpdate = ContinuousClock.now
        do {
            for try await byte in bytes {
                count += 1
                guard count <= limit else { throw Failure.invalidResponse }
                line.append(byte)
                guard byte == 10 else { continue }
                try Task.checkCancellation()
                guard let text = String(data: line, encoding: .utf8) else { throw Failure.invalidResponse }
                line.removeAll(keepingCapacity: true)
                let update = try parser.push(text)
                if let value = update.value { return value }
                if let preview = update.partial, preview != partial {
                    partial = preview
                    if ContinuousClock.now >= nextUpdate {
                        await onProgress(preview)
                        nextUpdate = .now + .milliseconds(80)
                    }
                }
                if let error = update.error { throw error }
            }
            guard let tail = String(data: line, encoding: .utf8) else { throw Failure.invalidResponse }
            let update = try parser.push(tail, final: true)
            if let value = update.value { return value }
            partial = update.partial ?? partial
            throw update.error ?? Failure.invalidResponse
        } catch {
            try Task.checkCancellation()
            if !partial.isEmpty {
                await onProgress(partial)
                if !(error is Failure) { throw Failure.interrupted }
            }
            throw error
        }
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
        try checkStatus(status, provider: provider)
        return try TranslationResponse.text(from: data, provider: provider)
    }

    private static func checkStatus(_ status: Int, provider: TranslationProvider? = nil) throws {
        if provider == .bilibili {
            if status == 504 { throw Failure.gatewayTimeout }
            if status == 502 || status == 503 { throw Failure.busy }
            if status == 404 { throw Failure.modelUnavailable }
        }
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
        case Failure.gatewayTimeout: "翻译网关超时，请缩短文本或稍后重试。"
        case Failure.interrupted: "翻译连接中断，译文未完成。"
        case Failure.busy: "翻译服务繁忙，请稍后重试。"
        case Failure.modelUnavailable: "模型不可用，请在服务配置中切换模型。"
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
