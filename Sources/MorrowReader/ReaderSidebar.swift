import SwiftUI

struct ReaderSidebar: View {
    let model: ReaderModel
    @AppStorage("readerSidebarView") private var mode: Mode = .outline
    @State private var temporaryMode: Mode?

    private enum Mode: String {
        case outline, pages
    }

    var body: some View {
        VStack(spacing: 0) {
            let selection = Binding(get: { model.isImmersive ? temporaryMode ?? mode : mode }, set: { value in
                if model.isImmersive { temporaryMode = value }
                else { mode = value }
            })
            Picker("边栏视图", selection: selection) {
                Text("目录").tag(Mode.outline)
                Text("页面").tag(Mode.pages)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .frame(height: 46)
            Divider().padding(.horizontal, 12)

            switch selection.wrappedValue {
            case .outline: ReaderOutlinePane(model: model)
            case .pages: PageThumbnailPane(model: model)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

private struct PageThumbnailPane: View {
    let model: ReaderModel

    var body: some View {
        if model.pageCount > 0 {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(0..<model.pageCount, id: \.self) { page in
                            PageThumbnailRow(model: model, page: page, isCurrent: page == model.page)
                        }
                    }
                    .padding(12)
                }
                .onChange(of: model.page, initial: true) {
                    scroll.scrollTo(model.page, anchor: .center)
                }
            }
            .id(model.documentID)
            .accessibilityLabel("页面缩略图")
        } else {
            Text("打开 PDF 后可查看页面缩略图。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
    }
}

private struct PageThumbnailRow: View {
    let model: ReaderModel
    let page: Int
    let isCurrent: Bool
    private var image = State<NSImage?>(wrappedValue: nil)

    init(model: ReaderModel, page: Int, isCurrent: Bool) {
        self.model = model
        self.page = page
        self.isCurrent = isCurrent
    }

    var body: some View {
        Button { model.controls.go(toPage: page) } label: {
            VStack(spacing: 7) {
                Group {
                    if let thumbnail = image.wrappedValue {
                        Image(nsImage: thumbnail).resizable().scaledToFit()
                    } else {
                        RoundedRectangle(cornerRadius: 2).fill(.quaternary)
                            .aspectRatio(0.76, contentMode: .fit)
                    }
                }
                .frame(maxWidth: 160, maxHeight: 170)
                .frame(height: 170)
                .accessibilityHidden(true)

                Text("\(page + 1)")
                    .font(.caption.monospacedDigit().weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(isCurrent ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("第 \(page + 1) 页")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .task {
            guard image.wrappedValue == nil else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            image.wrappedValue = model.thumbnail(for: page)
        }
        .onDisappear { image.wrappedValue = nil }
    }
}
