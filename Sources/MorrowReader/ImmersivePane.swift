import PDFKit
import SwiftUI

struct ImmersivePane<Toolbar: View>: View {
    let model: ReaderModel
    let configure: (TranslationProvider) -> Void
    let toolbar: Toolbar
    @State private var showsFullText = false

    init(model: ReaderModel, configure: @escaping (TranslationProvider) -> Void, @ViewBuilder toolbar: () -> Toolbar) {
        self.model = model
        self.configure = configure
        self.toolbar = toolbar()
    }

    private var engine: ImmersiveEngine { model.immersiveEngine }
    private var session: ImmersiveSession { model.immersive }
    private var viewport: ImmersiveViewport { model.immersiveViewport }

    private struct Focus: Equatable {
        let documentID: UUID
        let visible: [Int]
        let providers: [TranslationProvider]
        let settings: [TranslationSettings]
        let direction: TranslationDirection
        let revision: Int
        let prefetch: Bool
    }

    private var focus: Focus? {
        guard model.isImmersive, pending.isEmpty else { return nil }
        var visible = viewport.pages.map(\.index)
        guard !visible.isEmpty else { return nil }
        if let index = visible.firstIndex(of: model.page) { visible.swapAt(0, index) }
        let providers = model.pageProviders
        return Focus(documentID: model.documentID, visible: visible, providers: providers,
                     settings: providers.map { model.pageSettings(for: $0) }, direction: model.translationDirection,
                     revision: providers.contains(where: { $0.requiresSignIn }) ? model.doubaoSession.revision : 0,
                     prefetch: session.prefetch)
    }

    private var pending: [TranslationProvider] {
        model.pageProviders.filter { model.pageAccess(for: $0) != .approved }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Color(nsColor: .underPageBackgroundColor)
                ForEach(viewport.pages, id: \.index) { item in
                    if let page = model.document?.page(at: item.index) {
                        ImmersiveSheet(page: page, blocks: engine.pages[item.index] ?? [],
                                       reflow: session.reflow, progress: item.progress)
                            .frame(width: item.frame.width, height: item.frame.height)
                            .background(Color.white)
                            .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                            .position(x: item.frame.width > geometry.size.width ? item.frame.midX : geometry.size.width / 2,
                                      y: item.frame.midY)
                            .accessibilityLabel("第 \(item.index + 1) 页译文")
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .overlay { ImmersiveInput(viewport: viewport) }
            .overlay(alignment: .top) { options }
            .overlay(alignment: .bottom) { status }
        }
        .onChange(of: focus, initial: true) { _, next in
            guard let next else { engine.stop(); return }
            engine.focus(model: model, visible: next.visible, providers: next.providers, prefetch: next.prefetch)
        }
        .onDisappear { engine.stop() }
        .sheet(isPresented: $showsFullText) { fullText }
    }

    @ViewBuilder private var options: some View {
        if session.showsToolbar || !pending.isEmpty {
            ViewThatFits(in: .vertical) {
                optionContent.fixedSize(horizontal: false, vertical: true)
                ScrollView { optionContent }
            }
            .background(.regularMaterial)
        }
    }

    private var optionContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if session.showsToolbar {
                toolbar
                if !engine.prefetchProgress.isEmpty {
                    Text(engine.prefetchProgress).font(.caption).padding(.horizontal, 20)
                }
                Button("查看本页全文") { showsFullText = true }
                    .padding(.horizontal, 20)
                    .disabled(engine.pages[model.page]?.isEmpty != false)
            }
            ForEach(pending) { provider in
                accessCard(provider).padding(.horizontal, 20)
            }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func accessCard(_ provider: TranslationProvider) -> some View {
        let settings = model.pageSettings(for: provider)
        switch model.pageAccess(for: provider) {
        case .configure, .signIn:
            Button(provider.requiresSignIn ? "登录豆包" : "配置 \(provider.name)…") { configure(provider) }
        case .consent:
            let host = URL(string: settings.endpoint(for: provider))?.host() ?? provider.name
            Text("本次运行期间，允许 \(provider.name) 接收可见页面的全文。开启预翻译后，也会发送下一页文字。")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Button("允许发送到 \(host)") { session.approve(provider, settings: settings) }
        case .approved:
            EmptyView()
        }
    }

    @ViewBuilder private var status: some View {
        if pending.isEmpty && (engine.hasFailures || !engine.progress.isEmpty || session.reflow && !session.showsToolbar) {
            HStack {
                Text(engine.progress).font(.caption).monospacedDigit()
                if engine.hasFailures { Button("重试失败的段落") { engine.retry() } }
                if session.reflow && !session.showsToolbar {
                    Button("查看本页全文") { showsFullText = true }
                        .disabled(engine.pages[model.page]?.isEmpty != false)
                }
            }
            .controlSize(.small)
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .padding(8)
        }
    }

    private var fullText: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("第 \(model.page + 1) 页译文").font(.headline)
                Spacer()
                Button("完成") { showsFullText = false }.keyboardShortcut(.cancelAction)
            }
            ScrollView {
                Text((engine.pages[model.page] ?? []).map { $0.translation ?? $0.text }.joined(separator: "\n\n"))
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20).frame(width: 560, height: 440)
    }
}
