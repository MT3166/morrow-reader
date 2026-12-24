import Foundation
import JavaScriptCore

// Use a separate context per invocation so concurrent translations don't share a VM.
enum SharedTranslation {
    struct Provider: Decodable {
        let name: String
        let endpoint: String
        let model: String
        let maximumLength: Int
    }

    private struct Request: Decodable {
        let url: URL
        let method: String
        let headers: [String: String]
        let body: String
    }

    private struct Result<Value: Decodable>: Decodable {
        let value: Value?
        let error: TranslationAPI.Failure?

        func get() throws -> Value {
            if let value { return value }
            throw error ?? .invalidResponse
        }
    }

    private static let script: String? = Bundle.module.url(forResource: "translation-core", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    static let providers: [String: Provider] = {
        do { return try decode(context()?.evaluateScript("translationCore.providers")) }
        catch { preconditionFailure("The bundled translation provider catalog could not be loaded: \(error)") }
    }()

    private static func context() -> JSContext? {
        guard let script, let context = JSContext() else { return nil }
        context.evaluateScript(script)
        return context.exception == nil ? context : nil
    }

    private static func decode<Value: Decodable>(_ value: JSValue?) throws -> Value {
        guard let object = value?.toObject(), JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object),
              let decoded = try? JSONDecoder().decode(Value.self, from: data) else {
            throw TranslationAPI.Failure.invalidResponse
        }
        return decoded
    }

    private static func call<Value: Decodable>(_ method: String, arguments: [Any]) throws -> Value {
        guard let context = context() else { throw TranslationAPI.Failure.unavailable }
        let result: Result<Value> = try decode(context.evaluateScript("translationCore")?.invokeMethod(method, withArguments: arguments))
        return try result.get()
    }

    static func request(_ text: String, provider: TranslationProvider, settings: TranslationSettings,
                        source: String, direction: TranslationDirection) throws -> URLRequest {
        let descriptor: Request = try call("request", arguments: [provider.rawValue, text, source, direction.target.rawValue,
                                                                  ["model": settings.model, "secret": settings.secret]])
        var request = URLRequest(url: descriptor.url, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: provider == .bilibili ? 120 : 40)
        request.httpMethod = descriptor.method
        request.httpBody = Data(descriptor.body.utf8)
        for (name, value) in descriptor.headers { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }

    static func text(from data: Data, provider: TranslationProvider) throws -> String {
        guard let text = String(data: data, encoding: .utf8) else { throw TranslationAPI.Failure.invalidResponse }
        return try call("parse", arguments: [provider.rawValue, text])
    }

    static func splitBilibili(_ text: String, limit: Int = 800) throws -> [String] {
        try call("splitBilibili", arguments: [text, limit])
    }

    final class BilibiliStream {
        struct Update: Decodable {
            let value: String?
            let partial: String?
            let error: TranslationAPI.Failure?
        }

        private let parser: JSValue

        init() throws {
            guard let parser = SharedTranslation.context()?.evaluateScript("translationCore.bilibiliStream()") else {
                throw TranslationAPI.Failure.unavailable
            }
            self.parser = parser
        }

        func push(_ text: String, final: Bool = false) throws -> Update {
            try SharedTranslation.decode(parser.invokeMethod("push", withArguments: [text, final]))
        }
    }
}
