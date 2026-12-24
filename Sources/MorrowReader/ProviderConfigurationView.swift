import SwiftUI

struct ProviderConfigurationView: View {
    let provider: TranslationProvider
    let save: (TranslationSettings) throws -> Void
    @Environment(\.dismiss) private var dismiss
    private var draft: State<TranslationSettings>
    private var errorState = State<String?>(wrappedValue: nil)

    init(provider: TranslationProvider, settings: TranslationSettings, save: @escaping (TranslationSettings) throws -> Void) {
        self.provider = provider
        self.save = save
        self.draft = State(wrappedValue: settings)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(provider.name).font(.headline)
            Form {
                if provider.allowsEndpoint {
                    TextField("服务地址", text: draft.projectedValue.endpoint,
                              prompt: Text(provider.details.endpoint.isEmpty ? "https://…" : provider.details.endpoint))
                        .autocorrectionDisabled()
                }
                if provider == .bilibili {
                    HStack {
                        TextField("模型", text: draft.projectedValue.model, prompt: Text(provider.details.model))
                        Menu("选择模型") {
                            ForEach(["Index-Translate-2B", "Index-Translate-9B", "Index-Translate-35B-A3B"], id: \.self) { name in
                                Button(name) { draft.wrappedValue.model = name }
                            }
                        }
                        .fixedSize()
                    }
                } else if provider.usesModel {
                    TextField(provider == .azureOpenAI ? "部署名称" : "模型", text: draft.projectedValue.model,
                              prompt: Text(provider.details.model))
                        .autocorrectionDisabled()
                }
                if provider.requiresAccount {
                    TextField(accountLabel, text: draft.projectedValue.account).autocorrectionDisabled()
                }
                if provider.requiresSecret || provider.hasOptionalSecret {
                    SecureField(secretLabel, text: draft.projectedValue.secret)
                }
                if provider.usesRegion {
                    TextField("区域", text: draft.projectedValue.region,
                              prompt: Text(provider == .tencent ? "ap-beijing" : "eastasia"))
                        .autocorrectionDisabled()
                }
            }
            if let hint {
                Text(hint).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let error = errorState.wrappedValue {
                Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("储存") { saveDraft() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 490)
    }

    private var accountLabel: String {
        switch provider {
        case .tencent: "SecretId"
        case .transmart: "Client Key"
        case .youdao, .youdaoAI: "应用 ID（App Key）"
        default: "应用 ID"
        }
    }

    private var secretLabel: String {
        switch provider {
        case .tencent: "SecretKey"
        case .baidu, .youdao, .youdaoAI: "应用密钥"
        default: provider.hasOptionalSecret ? "API 密钥（可选）" : "API 密钥"
        }
    }

    private var hint: String? {
        switch provider {
        case .googleBrowser: "请输入你获授权使用的 Google 网页翻译 API 密钥。"
        case .azureOpenAI: "填写 Azure 资源地址与部署名称。可用资源根地址或 /openai/v1。"
        case .deepLX, .transmart, .hyMT: "填写你使用的服务地址。HTTPS 地址和本机 HTTP 地址均可。"
        case .bilibili: "留空使用默认模型 Index-Translate-35B-A3B。"
        default: nil
        }
    }

    private func saveDraft() {
        do {
            let settings = draft.wrappedValue.trimmed
            try TranslationAdapters.validate(settings, for: provider)
            try save(settings)
            dismiss()
        } catch is TranslationSettingsStore.KeychainFailure {
            errorState.wrappedValue = "无法写入 macOS 钥匙串。请解锁钥匙串后重试。"
        } catch {
            errorState.wrappedValue = TranslationAPI.message(for: error, provider: provider)
        }
    }
}
