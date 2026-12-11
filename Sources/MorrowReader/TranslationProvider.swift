import Foundation

struct ProviderDetails {
    enum Interface: Hashable {
        case googleWeb, googleBrowser, edge, doubaoWeb, chat, responses, gemini, anthropic, azureChat, qwenMT, hyMT
        case deepL, deepLX, transmart, caiyun, googleCloud, niuTrans, baidu, tencent, youdao, youdaoAI, azureTranslator
    }

    let name: String
    let interface: Interface
    let endpoint: String
    let model: String
    let builtIn: Bool

    init(_ name: String, _ interface: Interface, _ endpoint: String, _ model: String = "", builtIn: Bool = false) {
        self.name = name
        self.interface = interface
        self.endpoint = endpoint
        self.model = model
        self.builtIn = builtIn
    }
}

enum TranslationProvider: String, CaseIterable, Identifiable {
    case google, googleBrowser, bing, doubao, doubaoVolc, doubaoMicrosoft, bilibili
    case deepL, deepLX, deepSeek, openAIResponses, gemini, claude, openAIChat, qwenMT, openRouter, caiyun
    case hyMT, transmart, googleCloud, niuTrans, volc, plaMo, grok, glm, yi, bailian, baidu, qianfan
    case tencent, hunyuan, youdao, youdaoAI, siliconFlow, azureOpenAI, azureTranslator

    var id: Self { self }
    var name: String { details.name }
    var domain: String { URL(string: details.endpoint)?.host() ?? "" }

    var details: ProviderDetails {
        switch self {
        case .google: sharedDetails(.googleWeb)
        case .googleBrowser: .init("Google 翻译 2", .googleBrowser, "https://translate-pa.googleapis.com/v1/translateHtml", builtIn: true)
        case .bing: sharedDetails(.edge)
        case .doubao: .init("豆包翻译", .doubaoWeb, Self.doubaoEndpoint, builtIn: true)
        case .doubaoVolc: .init("豆包 · 火山翻译", .doubaoWeb, Self.doubaoEndpoint, builtIn: true)
        case .doubaoMicrosoft: .init("豆包 · 微软翻译", .doubaoWeb, Self.doubaoEndpoint, builtIn: true)
        case .bilibili: sharedDetails(.chat)
        case .deepL: .init("DeepL", .deepL, "https://api-free.deepl.com/v2")
        case .deepLX: .init("DeepLX", .deepLX, "")
        case .deepSeek: .init("DeepSeek", .chat, "https://api.deepseek.com/v1", "deepseek-chat")
        case .openAIResponses: .init("OpenAI Responses", .responses, "https://api.openai.com/v1", "gpt-4o-mini")
        case .gemini: .init("Gemini", .gemini, "https://generativelanguage.googleapis.com", "gemini-2.0-flash")
        case .claude: .init("Claude", .anthropic, "https://api.anthropic.com", "claude-3-5-haiku-latest")
        case .openAIChat: .init("OpenAI Chat", .chat, "https://api.openai.com/v1", "gpt-4o-mini")
        case .qwenMT: .init("Qwen MT", .qwenMT, "https://dashscope.aliyuncs.com/compatible-mode/v1", "qwen-mt-turbo")
        case .openRouter: .init("OpenRouter", .chat, "https://openrouter.ai/api/v1")
        case .caiyun: .init("彩云小译", .caiyun, "https://api.interpreter.caiyunai.com/v1")
        case .hyMT: .init("混元翻译", .hyMT, "", "tencent/HY-MT1.5-1.8B")
        case .transmart: .init("腾讯交互翻译", .transmart, "")
        case .googleCloud: .init("Google Cloud Translation", .googleCloud, "https://translation.googleapis.com/language/translate/v2")
        case .niuTrans: .init("牛翻译", .niuTrans, "https://api.niutrans.com/NiuTransServer/translation")
        case .volc: .init("火山翻译", .chat, "https://ark.cn-beijing.volces.com/api/v3")
        case .plaMo: .init("PLaMo", .chat, "https://api.platform.preferredai.jp/v1", "plamo-2.2-prime")
        case .grok: .init("Grok", .chat, "https://api.x.ai/v1", "grok-3-mini")
        case .glm: .init("智谱 GLM", .chat, "https://open.bigmodel.cn/api/paas/v4", "glm-4-flash")
        case .yi: .init("01.AI", .chat, "https://api.lingyiwanwu.com/v1", "yi-lightning")
        case .bailian: .init("阿里云百炼", .chat, "https://dashscope.aliyuncs.com/compatible-mode/v1", "qwen-plus")
        case .baidu: .init("百度翻译", .baidu, "https://fanyi-api.baidu.com/api/trans/vip/translate")
        case .qianfan: .init("百度千帆大模型", .chat, "https://qianfan.baidubce.com/v2")
        case .tencent: .init("腾讯翻译", .tencent, "https://tmt.tencentcloudapi.com")
        case .hunyuan: .init("腾讯混元大模型", .chat, "https://api.hunyuan.cloud.tencent.com/v1")
        case .youdao: .init("有道翻译", .youdao, "https://openapi.youdao.com/api")
        case .youdaoAI: .init("有道智云 AI 翻译", .youdaoAI, "https://openapi.youdao.com/proxy/http/llm-trans")
        case .siliconFlow: .init("硅基流动", .chat, "https://api.siliconflow.cn/v1")
        case .azureOpenAI: .init("Azure OpenAI", .azureChat, "")
        case .azureTranslator: .init("Azure AI Translator", .azureTranslator, "https://api.cognitive.microsofttranslator.com")
        }
    }

    private func sharedDetails(_ interface: ProviderDetails.Interface) -> ProviderDetails {
        guard let provider = SharedTranslation.providers[rawValue] else {
            preconditionFailure("Missing bundled translation provider: \(rawValue)")
        }
        return .init(provider.name, interface, provider.endpoint, provider.model, builtIn: true)
    }

    private static let doubaoEndpoint = DoubaoSession.endpoint.absoluteString

    var usesModel: Bool {
        switch details.interface {
        case .chat, .responses, .gemini, .anthropic, .azureChat, .qwenMT, .hyMT: true
        default: false
        }
    }
    var requiresAccount: Bool {
        switch details.interface {
        case .baidu, .tencent, .youdao, .youdaoAI, .transmart: true
        default: false
        }
    }
    var usesRegion: Bool { self == .tencent || self == .azureTranslator }
    var allowsEndpoint: Bool { !details.builtIn }
    var hasOptionalSecret: Bool { self == .deepLX || self == .transmart || self == .hyMT }
    var requiresSignIn: Bool { details.interface == .doubaoWeb }
    var requiresSecret: Bool { self != .google && self != .bing && self != .bilibili && !hasOptionalSecret && !requiresSignIn }
    var isConfigurable: Bool { allowsEndpoint || usesModel || requiresSecret }

    var maximumLength: Int {
        if let provider = SharedTranslation.providers[rawValue] { return provider.maximumLength }
        return switch details.interface {
        case .googleWeb, .googleBrowser, .edge: 1_800
        case .doubaoWeb: 4_000
        default: 5_000
        }
    }
}

struct TranslationSettings: Codable, Equatable {
    var endpoint = ""
    var model = ""
    var account = ""
    var secret = ""
    var region = ""

    func endpoint(for provider: TranslationProvider) -> String { endpoint.isEmpty ? provider.details.endpoint : endpoint }
    func model(for provider: TranslationProvider) -> String { model.isEmpty ? provider.details.model : model }

    var trimmed: Self {
        Self(endpoint: endpoint.trimmed, model: model.trimmed, account: account.trimmed, secret: secret.trimmed, region: region.trimmed)
    }
}

extension String {
    var trimmed: Self { trimmingCharacters(in: .whitespacesAndNewlines) }
}
