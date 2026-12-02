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
    private var controls: PDFControls { model.controls }
    let showsOutline: Bool
    @AppStorage("outlinePaneWidth") private var outlineWidth = 205.0
    @AppStorage("translationPaneWidth") private var translationWidth = 310.0
    private var paneDrag = GestureState<PaneDrag?>(wrappedValue: nil)
    private var selectionState = State<OutlineEntry.ID?>(wrappedValue: nil)
    private var passwordState = State(wrappedValue: "")
    private var searchState = State(wrappedValue: "")

    private var selectedSection: OutlineEntry.ID? {
        get { selectionState.wrappedValue }
        nonmutating set { selectionState.wrappedValue = newValue }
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
            let preferred = ReaderPaneWidths(width: geometry.size.width, showsOutline: showsOutline,
                                             preferredOutline: outlineWidth, preferredTranslation: translationWidth)
            let widths = paneDrag.wrappedValue.map { preferred.resizing($0.side, by: $0.delta) } ?? preferred
            HStack(spacing: 0) {
                if showsOutline {
                    outlinePane.frame(width: widths.outline)
                    paneDivider(.outline, width: widths.outline, preferred: preferred)
                }
                documentPane.frame(width: widths.document)
                paneDivider(.translation, width: widths.translation, preferred: preferred)
                TranslationPane(model: model).frame(width: widths.translation)
            }
        }
        .modifier(TranslationWork(model: model, request: model.request))
        .onChange(of: model.documentID) { selectedSection = nil }
        .onChange(of: model.page) {
            if let selectedSection, !model.outline.contains(where: { $0.contains(id: selectedSection, on: model.page) }) {
                self.selectedSection = nil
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
        VStack(spacing: 0) {
            if isFinding {
                PDFSearchBar(controls: controls, query: searchState.projectedValue) {
                    searchQuery = ""
                    controls.dismissSearch()
                    isFinding = false
                }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .background(Color(nsColor: .underPageBackgroundColor))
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
        ReaderPaneDivider(title: side == .outline ? "调整目录宽度" : "调整翻译栏宽度",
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

    private func savePaneWidth(_ side: ReaderPaneWidths.Side, from preferred: ReaderPaneWidths, by delta: CGFloat) {
        let widths = preferred.resizing(side, by: delta)
        switch side {
        case .outline: outlineWidth = widths.outline
        case .translation: translationWidth = widths.translation
        }
    }

    private var outlinePane: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneTitle(title: "目录", icon: "list.bullet")
            Divider().padding(.horizontal, 16)
            if model.outline.isEmpty {
                Text("此 PDF 没有内置目录")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(16)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(model.outline) { entry in
                            OutlineRow(entry: entry, activeID: activeSection) { selected in
                                selectedSection = selected.id
                                controls.go(to: selected)
                            }
                        }
                    }
                    .padding(10)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("目录")
    }

    private var activeSection: OutlineEntry.ID? {
        selectedSection ?? model.outline.last { ($0.page ?? .max) <= model.page }?.id
    }
}

private struct OutlineRow: View {
    let entry: OutlineEntry
    let activeID: OutlineEntry.ID?
    let action: (OutlineEntry) -> Void
    private var expansion = State(wrappedValue: false)

    private var isExpanded: Bool {
        get { expansion.wrappedValue }
        nonmutating set { expansion.wrappedValue = newValue }
    }

    private var isActive: Bool { activeID == entry.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 2) {
                if entry.children.isEmpty {
                    Color.clear.frame(width: 14, height: 24).accessibilityHidden(true)
                } else {
                    Button { isExpanded.toggle() } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .frame(width: 14, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(isExpanded ? "收起 \(entry.title) 子目录" : "展开 \(entry.title) 子目录")
                }
                Button {
                    if entry.destination != nil { action(entry) } else { isExpanded.toggle() }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(entry.title)
                            .font(.callout.weight(isActive ? .semibold : .regular))
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        if let page = entry.page {
                            Text("\(page + 1)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 7)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(entry.destination == nil && entry.children.isEmpty)
                .accessibilityAddTraits(isActive ? .isSelected : [])
                .help(entry.title)
            }
            .padding(.trailing, 4)
            .background(isActive ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))

            if isExpanded {
                ForEach(entry.children) { child in
                    OutlineRow(entry: child, activeID: activeID, action: action)
                        .padding(.leading, 12)
                }
            }
        }
    }
}

private extension OutlineEntry {
    func contains(id: ID, on page: Int) -> Bool {
        if self.id == id { return self.page == page }
        return children.contains { $0.contains(id: id, on: page) }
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
