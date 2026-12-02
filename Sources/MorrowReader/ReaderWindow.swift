import AppKit
import SwiftUI

struct ReaderWindow: View {
    let workspace: ReaderWorkspace
    let openPDFs: () -> Void
    @AppStorage("showsOutline") private var showsOutline = true
    private var finding = State(wrappedValue: false)
    private var isFinding: Bool {
        get { finding.wrappedValue }
        nonmutating set { finding.wrappedValue = newValue }
    }

    private var reader: ReaderModel { workspace.activeReader }
    private var controls: PDFControls { reader.controls }

    var body: some View {
        let selectedID = workspace.selectedID
        VStack(spacing: 0) {
            header
            ReaderView(model: reader, openPDFs: openPDFs, openFiles: workspace.open, isFinding: finding.projectedValue, unlock: { password in
                workspace.unlock(selectedID, with: password)
            }, cancelUnlock: {
                workspace.cancelUnlock(selectedID)
            }, showsOutline: showsOutline)
            .id(selectedID)
        }
        .onChange(of: workspace.selectedID) {
            isFinding = false
        }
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
            dragArea(width: 78)
            headerButton(showsOutline ? "收起目录" : "展开目录", icon: "sidebar.left") { showsOutline.toggle() }
            if !workspace.tabs.isEmpty { tabList }
            headerButton("打开 PDF（⌘O）", icon: "plus", action: openPDFs)
            if workspace.tabs.isEmpty {
                Spacer(minLength: 0)
            }
            dragArea(width: 28)
            if reader.document != nil { readingControls }
        }
        .padding(.trailing, 8)
        .frame(height: 36)
        .background {
            Color(nsColor: .windowBackgroundColor)
                .gesture(WindowDragGesture())
        }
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
            }
            .scrollIndicators(.hidden)
            .onChange(of: workspace.selectedID, initial: true) {
                if let id = workspace.selectedID { scroll.scrollTo(id) }
            }
        }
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
            headerButton("缩小", icon: "minus.magnifyingglass") { controls.zoomOut() }
                .disabled(reader.zoom <= PDFControls.minimumZoom + 0.001)
            zoomMenu
            headerButton("放大", icon: "plus.magnifyingglass") { controls.zoomIn() }
                .keyboardShortcut("+")
                .disabled(reader.zoom >= PDFControls.maximumZoom - 0.001)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("PDF 阅读工具")
    }

    private var zoomMenu: some View {
        let percent = "\(Int((reader.zoom * 100).rounded()))%"
        return Menu {
            Button("适合宽度") { controls.fit() }
            Divider()
            ForEach([50, 75, 100, 125, 150, 200, 300, 400], id: \.self) { scale in
                Button("\(scale)%") { controls.setZoom(CGFloat(scale) / 100) }
            }
        } label: {
            Text(percent)
                .font(.callout.monospacedDigit())
                .frame(minWidth: 34)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("PDF 缩放比例")
        .accessibilityValue(percent)
        .help("选择缩放比例或适合宽度")
    }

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

    private func dragArea(width: CGFloat) -> some View {
        Color.clear
            .frame(width: width, height: 36)
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
            .accessibilityHidden(true)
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
    }
}
