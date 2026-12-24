import AppKit
import SwiftUI

struct TranslationPane: View {
    var model: ReaderModel
    let setDirection: @MainActor (TranslationDirection) -> Void
    private var copyState = State<String?>(wrappedValue: nil)
    private var configurationProvider = State<String?>(wrappedValue: nil)
    private var showsDoubaoSignIn = State(wrappedValue: false)
    private var storageError = State<String?>(wrappedValue: nil)
    private let settingsStore = TranslationSettingsStore()

    init(model: ReaderModel, setDirection: @escaping @MainActor (TranslationDirection) -> Void) {
        self.model = model
        self.setDirection = setDirection
    }

    private var copiedText: String? {
        get { copyState.wrappedValue }
        nonmutating set { copyState.wrappedValue = newValue }
    }

    var body: some View {
        Group {
            if model.isImmersive {
                ImmersivePane(model: model, configure: { configure($0) }) {
                    providerPicker
                    pageOptions
                }
            } else {
                selectionPane
            }
        }
        .onChange(of: model.selection) { copiedText = nil }
        .onChange(of: model.request?.id) { copiedText = nil }
        .onChange(of: model.doubaoSession.revision) {
            model.refreshDoubaoTranslation()
        }
        .onChange(of: model.pageProviders, initial: true) { refreshDoubaoSignIn() }
        .sheet(isPresented: showsDoubaoSignIn.projectedValue, onDismiss: {
            Task { await model.doubaoSession.refresh() }
        }) {
            DoubaoSignInView(session: model.doubaoSession)
        }
        .sheet(isPresented: Binding(
            get: { configurationProvider.wrappedValue != nil },
            set: { if !$0 { configurationProvider.wrappedValue = nil } }
        )) {
            if let selection = configurationProvider.wrappedValue, let provider = TranslationProvider(rawValue: selection) {
                ProviderConfigurationView(provider: provider, settings: model.pageSettings(for: provider)) { settings in
                    try settingsStore.save(settings, for: provider)
                    model.applyConfiguration(settings, for: provider)
                    storageError.wrappedValue = nil
                }
            }
        }
    }

    private var selectionPane: some View {
        VStack(spacing: 0) {
            PaneTitle(title: "划词翻译", icon: "translate")
                .overlay(alignment: .trailing) {
                    Button("沉浸模式", systemImage: "rectangle.split.2x1") { model.toggleImmersive() }
                        .controlSize(.small)
                        .disabled(model.document == nil)
                        .padding(.trailing, 16)
                }
            providerPicker
            Divider().padding(.horizontal, 16)
            if let selection = model.selection {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline) {
                                sectionLabel("原文")
                                Spacer()
                                Text("第 \(selection.page + 1) 页")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Text(selection.text)
                                .font(.system(size: 14, design: .serif))
                                .lineSpacing(3)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Divider()
                        VStack(alignment: .leading, spacing: 13) {
                            HStack {
                                sectionLabel(model.translationDirection.target.title)
                                Spacer()
                                if case let .translated(text) = model.translation {
                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(text, forType: .string)
                                        copiedText = text
                                    } label: {
                                        Label(copiedText == text ? "已复制" : "复制译文", systemImage: copiedText == text ? "checkmark" : "document.on.document")
                                            .labelStyle(.iconOnly)
                                    }
                                    .buttonStyle(.borderless)
                                    .controlSize(.small)
                                    .help(copiedText == text ? "已复制" : "复制译文")
                                }
                            }
                            translationContent
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 22)
                }
                .defaultScrollAnchor(.top, for: .initialOffset)
                .id(selection)
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    Image(systemName: "character.cursor.ibeam")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text("选中一段文字").font(.title3.weight(.semibold))
                    Text("在 PDF 中拖动选中词句，译文会显示在这里。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !model.isTranslationEnabled {
                        Divider().padding(.vertical, 6)
                        enableProvider
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(22)
            }
        }
        .background(.background)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("划词翻译")
    }

    private func refreshDoubaoSignIn() {
        guard model.pageProviders.contains(where: { $0.requiresSignIn }) else { return }
        Task { @MainActor in
            await model.doubaoSession.refresh()
            model.refreshDoubaoTranslation()
        }
    }

    private func configure(_ provider: TranslationProvider) {
        if provider.requiresSignIn { showsDoubaoSignIn.wrappedValue = true }
        else { configurationProvider.wrappedValue = provider.rawValue }
    }

    private var pageOptions: some View {
        @Bindable var session = model.immersive
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("并发服务", selection: Binding(
                    get: { session.secondary?.rawValue ?? "" },
                    set: { selectSecondary(TranslationProvider(rawValue: $0)) }
                )) {
                    Text("不使用").tag("")
                    ForEach(TranslationProvider.allCases.filter { $0 != model.translationProvider }) { provider in
                        Text(provider.name).tag(provider.rawValue)
                    }
                }
                if let provider = session.secondary, provider.isConfigurable || provider.requiresSignIn {
                    Button(provider.requiresSignIn ? "豆包账户" : "配置") { configure(provider) }
                }
            }
            Toggle("预翻译下一页", isOn: $session.prefetch)
            Picker("排版", selection: $session.reflow) {
                Text("保留版式").tag(false)
                Text("文字重排").tag(true)
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 20)
    }

    private func selectSecondary(_ provider: TranslationProvider?) {
        storageError.wrappedValue = nil
        do {
            var settings = TranslationSettings()
            if let provider, provider.isConfigurable { settings = try settingsStore.configuration(for: provider) }
            model.immersive.selectSecondary(provider, settings: settings)
        } catch { storageError.wrappedValue = "无法读取钥匙串中的服务配置。" }
    }

    private var providerPicker: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Picker("翻译服务", selection: Binding(
                    get: { model.translationProvider.rawValue },
                    set: { if let provider = TranslationProvider(rawValue: $0) { selectProvider(provider) } }
                )) {
                    Section("内置服务") {
                        ForEach(TranslationProvider.allCases.filter(\.details.builtIn)) { provider in
                            Text(provider.name).tag(provider.rawValue)
                        }
                    }
                    Section("可配置服务") {
                        ForEach(TranslationProvider.allCases.filter { !$0.details.builtIn }) { provider in
                            Text(provider.name).tag(provider.rawValue)
                        }
                    }
                }
                .pickerStyle(.menu)

                if model.translationProvider.requiresSignIn {
                    Button(model.doubaoSession.isSignedIn ? "豆包账户" : "登录豆包") {
                        showsDoubaoSignIn.wrappedValue = true
                    }
                    .controlSize(.small)
                } else if model.translationProvider.isConfigurable {
                    Button { configurationProvider.wrappedValue = model.translationProvider.rawValue } label: {
                        Label("配置当前服务", systemImage: "gearshape")
                            .labelStyle(.iconOnly)
                    }
                    .help("配置当前服务")
                }
            }
            Picker("翻译方向", selection: Binding(get: { model.translationDirection }, set: { setDirection($0) })) {
                ForEach(TranslationDirection.allCases) { direction in
                    Text(direction.title).tag(direction)
                }
            }
            .pickerStyle(.menu)
            if let error = storageError.wrappedValue {
                Text(error).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
    }

    private func selectProvider(_ provider: TranslationProvider) {
        storageError.wrappedValue = nil
        var settings = TranslationSettings()
        if provider.isConfigurable {
            do { settings = try settingsStore.configuration(for: provider) }
            catch { storageError.wrappedValue = "无法读取钥匙串中的服务配置。" }
        }
        model.useTranslationProvider(provider, settings: settings)
    }

    private var enableProvider: some View {
        VStack(alignment: .leading, spacing: 9) {
            let provider = model.translationProvider
            let host = URL(string: model.translationSettings.endpoint(for: provider))?.host()
            Text(model.isTranslationConfigured
                 ? "启用后，划选的文字会发送至 \(host ?? provider.name)。"
                 : provider.requiresSignIn ? "请登录豆包。会话过期时需重新登录。" : "配置 \(provider.name) 后可开始翻译。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.isTranslationConfigured {
                Button("启用当前服务") { model.enableTranslation() }
            } else if provider.requiresSignIn {
                Button("登录豆包") { showsDoubaoSignIn.wrappedValue = true }
            } else {
                Button("配置服务…") { configurationProvider.wrappedValue = provider.rawValue }
            }
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var translationContent: some View {
        if let partial = model.partialTranslation {
            Text(partial).font(.system(size: 15)).lineSpacing(4).textSelection(.enabled)
        }
        switch model.translation {
        case .idle:
            if !model.isTranslationEnabled { enableProvider }
        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在翻译…").font(.callout).foregroundStyle(.secondary)
            }
        case let .translated(text):
            Text(text)
                .font(.system(size: 15))
                .lineSpacing(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let request = model.request {
                Text(request.provider.name).font(.caption).foregroundStyle(.secondary)
            } else if model.isSample {
                Text("示例译文").font(.caption).foregroundStyle(.secondary)
                if !model.isTranslationEnabled { enableProvider }
            }
        case let .failed(message):
            if model.partialTranslation != nil { Text("译文未完成").font(.caption) }
            if model.translationProvider.requiresSignIn && !model.isTranslationConfigured {
                enableProvider
            } else {
                Text(message).font(.callout).foregroundStyle(.secondary)
                Button("重试") { model.retryTranslation() }
                    .controlSize(.small)
            }
        }
    }
}
