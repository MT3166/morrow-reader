import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ReaderView: View {
    @Bindable var model: ReaderModel
    let openPDFs: () -> Void
    let openFiles: ([URL]) -> Void
    @Binding var isFinding: Bool
    let unlock: (String) -> Void
    let cancelUnlock: () -> Void
    let setTranslationDirection: @MainActor (TranslationDirection) -> Void
    private var controls: PDFControls { model.controls }
    let showsOutline: Bool
    @AppStorage("outlinePaneWidth") private var outlineWidth = 205.0
    @AppStorage("translationPaneWidth") private var translationWidth = 310.0
    private var paneDrag = GestureState<PaneDrag?>(wrappedValue: nil)
    private var passwordState = State(wrappedValue: "")
    private var searchState = State(wrappedValue: "")

    init(model: ReaderModel, openPDFs: @escaping () -> Void, openFiles: @escaping ([URL]) -> Void,
         isFinding: Binding<Bool>, unlock: @escaping (String) -> Void, cancelUnlock: @escaping () -> Void,
         setTranslationDirection: @escaping @MainActor (TranslationDirection) -> Void, showsOutline: Bool) {
        self.model = model
        self.openPDFs = openPDFs
        self.openFiles = openFiles
        self._isFinding = isFinding
        self.unlock = unlock
        self.cancelUnlock = cancelUnlock
        self.setTranslationDirection = setTranslationDirection
        self.showsOutline = showsOutline
    }

    private var password: String {
        get { passwordState.wrappedValue }
        nonmutating set { passwordState.wrappedValue = newValue }
    }

    private var searchQuery: String {
        get { searchState.wrappedValue }
        nonmutating set { searchState.wrappedValue = newValue }
    }

    private struct PaneDrag {
        let side: ReaderPaneWidths.Side
        let delta: CGFloat
    }

    var body: some View {
        GeometryReader { geometry in
            let preferred = preferredWidths(in: geometry.size.width)
            let widths = paneDrag.wrappedValue.map { preferred.resizing($0.side, by: $0.delta, immersive: model.isImmersive) } ?? preferred
            HStack(spacing: 0) {
                if showsOutline {
                    ReaderSidebar(model: model).frame(width: widths.outline)
                    paneDivider(.outline, width: widths.outline, preferred: preferred)
                }
                documentPane.frame(width: widths.document)
                paneDivider(.translation, width: widths.translation, preferred: preferred)
                TranslationPane(model: model, setDirection: setTranslationDirection).frame(width: widths.translation)
            }
        }
        .modifier(TranslationWork(model: model, request: model.isImmersive ? nil : model.request))
        .onExitCommand {
            if isFinding {
                controls.dismissSearch()
                searchQuery = ""
                isFinding = false
            } else if model.isImmersive {
                if model.immersive.showsToolbar { model.immersive.showsToolbar = false }
                else { model.toggleImmersive() }
            }
        }
        .alert("无法打开 PDF", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .sheet(isPresented: Binding(
            get: { model.passwordTitle != nil },
            set: { if !$0 { cancelUnlock(); password = "" } }
        )) {
            VStack(alignment: .leading, spacing: 16) {
                Text("解锁 PDF").font(.headline)
                Text(model.passwordTitle ?? "").foregroundStyle(.secondary)
                SecureField("PDF 密码", text: passwordState.projectedValue)
                if let error = model.passwordError {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
                HStack {
                    Spacer()
                    Button("取消", role: .cancel) { cancelUnlock(); password = "" }
                    Button("解锁") { unlock(password); password = "" }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(24)
            .frame(width: 320)
        }
    }

    private var documentPane: some View {
        let layout = model.isImmersive ? AnyLayout(ZStackLayout(alignment: .top)) : AnyLayout(VStackLayout(spacing: 0))
        return layout {
            if isFinding {
                PDFSearchBar(controls: controls, query: searchState.projectedValue) {
                    searchQuery = ""
                    controls.dismissSearch()
                    isFinding = false
                }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .background(Color(nsColor: .underPageBackgroundColor))
                    .zIndex(1)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            PDFCanvas(model: model, controls: controls)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if model.document == nil {
                        ContentUnavailableView {
                            Label("打开 PDF 开始阅读", systemImage: "doc.richtext")
                        } actions: {
                            Button("打开 PDF…", action: openPDFs)
                        }
                        .background(.background)
                    }
                }
        }
        .animation(.easeOut(duration: 0.16), value: isFinding)
        .onChange(of: model.documentID) {
            searchQuery = ""
            controls.dismissSearch()
            isFinding = false
        }
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter { $0.isFileURL && $0.pathExtension.lowercased() == "pdf" }
                if !files.isEmpty { openFiles(files) }
                return !files.isEmpty
            }
    }

    private func paneDivider(_ side: ReaderPaneWidths.Side, width: CGFloat, preferred: ReaderPaneWidths) -> some View {
        ReaderPaneDivider(title: side == .outline ? "调整边栏宽度" : "调整翻译栏宽度",
                          width: width, isDragging: paneDrag.wrappedValue?.side == side,
                          increment: side == .outline ? 24 : -24) { delta in
            savePaneWidth(side, from: preferred, by: delta)
        }
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .updating(paneDrag.projectedValue) { value, drag, _ in
                drag = PaneDrag(side: side, delta: value.translation.width)
            }
            .onEnded { value in
                savePaneWidth(side, from: preferred, by: value.translation.width)
            })
    }

    private func preferredWidths(in width: CGFloat) -> ReaderPaneWidths {
        let session = model.immersive
        let savedOutline = CGFloat(outlineWidth)
        let outline = model.isImmersive ? (session.outlineWidth ?? savedOutline) : savedOutline
        let widths = ReaderPaneWidths(width: width, showsOutline: showsOutline, preferredOutline: outline,
                                      preferredTranslation: translationWidth, immersive: model.isImmersive)
        guard model.isImmersive, let translation = session.translationWidth else { return widths }
        return widths.resizing(.translation, by: widths.translation - translation, immersive: true)
    }

    private func savePaneWidth(_ side: ReaderPaneWidths.Side, from preferred: ReaderPaneWidths, by delta: CGFloat) {
        let widths = preferred.resizing(side, by: delta, immersive: model.isImmersive)
        if model.isImmersive {
            if side == .outline { model.immersive.outlineWidth = widths.outline }
            model.immersive.translationWidth = widths.translation
            return
        }
        switch side {
        case .outline: outlineWidth = widths.outline
        case .translation: translationWidth = widths.translation
        }
    }
}

struct PaneTitle: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title).font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
        .padding(.horizontal, 17)
        .frame(height: 50)
    }
}
