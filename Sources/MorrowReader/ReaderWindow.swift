import AppKit
import SwiftUI

struct ReaderWindow: View {
    let workspace: ReaderWorkspace
    let openPDFs: () -> Void
    @AppStorage("showsOutline") private var showsOutline = true
    private var tabContentWidth = State<CGFloat?>(wrappedValue: nil)
    private var finding = State(wrappedValue: false)
    private var showsZoomOptions = State(wrappedValue: false)
    private var isFinding: Bool {
        get { finding.wrappedValue }
        nonmutating set { finding.wrappedValue = newValue }
    }

    private var reader: ReaderModel { workspace.activeReader }
    private var outlineVisible: Bool { reader.isImmersive ? reader.immersive.showsOutline : showsOutline }
    private var controls: PDFControls { reader.controls }

    init(workspace: ReaderWorkspace, openPDFs: @escaping () -> Void) {
        self.workspace = workspace
        self.openPDFs = openPDFs
    }

    var body: some View {
        let selectedID = workspace.selectedID
        VStack(spacing: 0) {
            header
            ReaderView(model: reader, openPDFs: openPDFs, openFiles: workspace.open, isFinding: finding.projectedValue, unlock: { password in
                workspace.unlock(selectedID, with: password)
            }, cancelUnlock: {
                workspace.cancelUnlock(selectedID)
            }, setTranslationDirection: workspace.setTranslationDirection, showsOutline: outlineVisible)
            .id(selectedID)
        }
        .overlayPreferenceValue(PDFZoomAnchor.self) { anchor in
            if showsZoomOptions.wrappedValue, let anchor {
                GeometryReader { geometry in
                    let button = geometry[anchor]
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture(perform: dismissZoomOptions)
                            .accessibilityHidden(true)
                        PDFZoomOptions(reader: reader, dismiss: dismissZoomOptions)
                            .offset(x: min(max(8, button.midX - PDFZoomOptions.width / 2),
                                           geometry.size.width - PDFZoomOptions.width - 8),
                                    y: button.maxY + 5)
                    }
                }
            }
        }
        .onChange(of: workspace.selectedID) {
            isFinding = false
            dismissZoomOptions()
        }
        .onChange(of: reader.documentID) { dismissZoomOptions() }
        .onReceive(NotificationCenter.default.publisher(for: .readerFindRequested)) { _ in
            if reader.document != nil { isFinding = true }
        }
        .background { FindShortcutMonitor(isFinding: finding.projectedValue) }
        .ignoresSafeArea(.container, edges: .top)
        .navigationTitle(reader.title)
    }

    private var header: some View {
        HStack(spacing: 4) {
            // Leave room for the standard macOS window buttons.
            Color.clear.frame(width: 78).accessibilityHidden(true)
            headerButton(outlineVisible ? "收起边栏" : "展开边栏", icon: "sidebar.left") {
                if reader.isImmersive {
                    reader.immersiveViewport.preservePosition()
                    reader.immersive.showsOutline.toggle()
                } else { showsOutline.toggle() }
            }
            if !workspace.tabs.isEmpty { tabList }
            headerButton("打开 PDF（⌘O）", icon: "plus", action: openPDFs)
            WindowDragArea()
                .frame(minWidth: 36, maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
            if reader.document != nil { readingControls }
        }
        .padding(.trailing, 8)
        .frame(height: 36)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
    }

    private var tabList: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(workspace.tabs) { tab in
                        tabItem(tab).id(tab.id)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                    tabContentWidth.wrappedValue = width
                }
            }
            .frame(maxWidth: tabContentWidth.wrappedValue)
            .scrollIndicators(.hidden)
            .onChange(of: workspace.selectedID, initial: true) {
                if let id = workspace.selectedID { scroll.scrollTo(id) }
            }
        }
        .layoutPriority(1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("PDF 标签")
    }

    private var readingControls: some View {
        HStack(spacing: 3) {
            headerButton("上一页", icon: "chevron.up") { controls.go(toPage: reader.page - 1) }
                .disabled(reader.page == 0)
            Text("\(reader.page + 1) / \(reader.pageCount)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("第 \(reader.page + 1) 页，共 \(reader.pageCount) 页")
            headerButton("下一页", icon: "chevron.down") { controls.go(toPage: reader.page + 1) }
                .disabled(reader.page + 1 >= reader.pageCount)
            Divider().frame(height: 13).padding(.horizontal, 3)
            PDFZoomControl(reader: reader, showsOptions: showsZoomOptions.projectedValue)
            if reader.isImmersive {
                let expanded = reader.immersive.showsToolbar
                headerButton(expanded ? "收起翻译工具栏" : "展开翻译工具栏", icon: expanded ? "chevron.up" : "chevron.down") {
                    reader.immersive.showsToolbar.toggle()
                }
                Button("退出沉浸") { reader.toggleImmersive() }
                    .controlSize(.small)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("PDF 阅读工具")
    }

    private func dismissZoomOptions() { showsZoomOptions.wrappedValue = false }

    private func headerButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .frame(width: 25, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .help(title)
    }

    private func tabItem(_ tab: ReaderTab) -> some View {
        let active = workspace.selectedID == tab.id
        return HStack(spacing: 3) {
            Button { workspace.select(tab.id) } label: {
                Label(tab.title, systemImage: tab.reader.passwordTitle == nil ? "doc.richtext" : "lock.doc")
                    .font(.callout.weight(active ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 64, maxWidth: 190, alignment: .leading)
                    .padding(.leading, 8)
                    .frame(height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tab.tooltip)
            .accessibilityAddTraits(active ? .isSelected : [])
            Button { workspace.close(tab.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 22, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("关闭 \(tab.title)")
            .accessibilityLabel("关闭 \(tab.title)")
        }
        .padding(.trailing, 3)
        .frame(height: 27)
        .background(active ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 5))
        .contextMenu {
            if let url = tab.url {
                Button("复制文件路径") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.path, forType: .string)
                }
                Button("在文件夹中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                Divider()
            }
            Button("关闭标签") { workspace.close(tab.id) }
        }
    }
}
