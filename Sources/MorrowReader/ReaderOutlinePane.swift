import SwiftUI

struct ReaderOutlinePane: View {
    let model: ReaderModel
    private var selectionState = State<OutlineEntry.ID?>(wrappedValue: nil)
    private var draftState = State<ChapterDraft?>(wrappedValue: nil)
    private var confirmsRegeneration = State(wrappedValue: false)

    init(model: ReaderModel) { self.model = model }

    private var selectedSection: OutlineEntry.ID? {
        get { selectionState.wrappedValue }
        nonmutating set { selectionState.wrappedValue = newValue }
    }

    private var draft: ChapterDraft? {
        get { draftState.wrappedValue }
        nonmutating set { draftState.wrappedValue = newValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.customOutline.isEmpty {
                HStack(spacing: 12) {
                    Spacer(minLength: 0)
                    Button { confirmsRegeneration.wrappedValue = true } label: {
                        Label("重新生成目录", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                    }
                    .help("重新生成目录")
                    Button { draft = ChapterDraft(currentPage: model.page) } label: {
                        Label("添加章节", systemImage: "plus").labelStyle(.iconOnly)
                    }
                    .help("添加章节")
                }
                .buttonStyle(.borderless)
                .disabled(draft != nil || model.isGeneratingOutline)
                .padding(.horizontal, 16)
                .frame(height: 34)
            }
            if let draft {
                ChapterEditor(draft: draft, pageCount: model.pageCount, save: { title, page in
                    model.saveCustomChapter(title: title, pageIndex: page, replacing: draft.chapterID)
                    self.draft = nil
                }, cancel: { self.draft = nil }, remove: {
                    if let id = draft.chapterID { model.removeCustomChapter(id: id) }
                    self.draft = nil
                })
                .id(draft.id)
                Divider().padding(.horizontal, 16)
            }
            if model.outline.isEmpty {
                if model.canCustomizeOutline && draft == nil { emptyOutline }
            } else {
                if model.isGeneratingOutline {
                    generationProgress.padding(12)
                } else if model.foundNoOutlineChapters {
                    Text("未识别到章节，已保留现有目录。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(12)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(model.outline) { entry in
                            if let chapterID = UUID(uuidString: entry.id) {
                                OutlineRow(entry: entry, activeID: activeSection, action: select, edit: {
                                    draft = ChapterDraft(currentPage: model.page, entry: entry, chapterID: chapterID)
                                }, editing: draft != nil || model.isGeneratingOutline)
                            } else {
                                OutlineRow(entry: entry, activeID: activeSection, action: select)
                            }
                        }
                    }
                    .padding(10)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("目录")
        .alert("重新生成目录？", isPresented: confirmsRegeneration.projectedValue) {
            Button("取消", role: .cancel) {}
            Button("重新生成", role: .destructive) { model.generateCustomOutline(replacingExisting: true) }
        } message: {
            Text("识别成功后会替换现有目录，包括手动编辑的章节。")
        }
        .onChange(of: model.documentID) {
            selectedSection = nil
            draft = nil
        }
        .onChange(of: model.page) {
            if let selectedSection, !model.outline.contains(where: { $0.contains(id: selectedSection, on: model.page) }) {
                self.selectedSection = nil
            }
        }
    }

    private var emptyOutline: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.isGeneratingOutline {
                generationProgress
            } else {
                Text(model.foundNoOutlineChapters ? "未识别到章节，可手动添加。" : "此 PDF 没有内置目录")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.foundNoOutlineChapters {
                    Button("生成目录") { model.generateCustomOutline() }
                }
                Button("添加章节") { draft = ChapterDraft(currentPage: model.page) }
            }
        }
        .controlSize(.small)
        .padding(16)
    }

    private var generationProgress: some View {
        HStack(spacing: 7) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text("正在识别章节…").font(.callout).foregroundStyle(.secondary)
        }
    }

    private var activeSection: OutlineEntry.ID? {
        if let selectedSection, model.outline.contains(where: { $0.contains(id: selectedSection, on: model.page) }) {
            return selectedSection
        }
        if !model.customOutline.isEmpty, let firstOnPage = model.outline.first(where: { $0.page == model.page }) {
            return firstOnPage.id
        }
        return model.outline.last { ($0.page ?? .max) <= model.page }?.id
    }

    private func select(_ entry: OutlineEntry) {
        selectedSection = entry.id
        model.controls.go(to: entry)
    }
}

private struct ChapterDraft: Identifiable {
    let id = UUID()
    let chapterID: UUID?
    let title: String
    let page: String

    init(currentPage: Int, entry: OutlineEntry? = nil, chapterID: UUID? = nil) {
        self.chapterID = chapterID
        title = entry?.title ?? ""
        page = String((entry?.page ?? currentPage) + 1)
    }
}

private struct ChapterEditor: View {
    let draft: ChapterDraft
    let pageCount: Int
    let save: (String, Int) -> Void
    let cancel: () -> Void
    let remove: () -> Void
    private var title: State<String>
    private var page: State<String>
    @FocusState private var focusesTitle: Bool

    init(draft: ChapterDraft, pageCount: Int, save: @escaping (String, Int) -> Void,
         cancel: @escaping () -> Void, remove: @escaping () -> Void) {
        self.draft = draft
        self.pageCount = pageCount
        self.save = save
        self.cancel = cancel
        self.remove = remove
        title = State(initialValue: draft.title)
        page = State(initialValue: draft.page)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(draft.chapterID == nil ? "添加章节" : "编辑章节")
                .font(.callout.weight(.semibold))
            TextField("章节标题", text: title.projectedValue)
                .accessibilityLabel("章节标题")
                .focused($focusesTitle)
            HStack {
                Text("页码").font(.callout).foregroundStyle(.secondary)
                TextField("页码", text: page.projectedValue)
                    .monospacedDigit()
                    .accessibilityLabel("页码")
            }
            if pageNumber == nil {
                Text("请输入 1 至 \(pageCount) 之间的页码")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                if draft.chapterID != nil {
                    Button(role: .destructive, action: remove) {
                        Label("删除章节", systemImage: "trash").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help("删除章节")
                }
                Spacer(minLength: 0)
                Button("取消", action: cancel).keyboardShortcut(.cancelAction)
                Button("保存", action: submit)
                    .buttonStyle(.borderedProminent)
                    .disabled(pageNumber == nil || title.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .controlSize(.small)
        .padding(12)
        .onAppear { focusesTitle = true }
        .onSubmit(submit)
    }

    private var pageNumber: Int? {
        guard let number = Int(page.wrappedValue.trimmingCharacters(in: .whitespaces)),
              number > 0, number <= pageCount else { return nil }
        return number
    }

    private func submit() {
        let text = title.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pageNumber, !text.isEmpty else { return }
        save(text, pageNumber - 1)
    }
}

private struct OutlineRow: View {
    let entry: OutlineEntry
    let activeID: OutlineEntry.ID?
    let action: (OutlineEntry) -> Void
    var edit: (() -> Void)? = nil
    var editing = false
    private var expansion = State(wrappedValue: false)

    init(entry: OutlineEntry, activeID: OutlineEntry.ID?, action: @escaping (OutlineEntry) -> Void,
         edit: (() -> Void)? = nil, editing: Bool = false) {
        self.entry = entry
        self.activeID = activeID
        self.action = action
        self.edit = edit
        self.editing = editing
    }

    private var isExpanded: Bool {
        get { expansion.wrappedValue }
        nonmutating set { expansion.wrappedValue = newValue }
    }

    private var isActive: Bool { activeID == entry.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 2) {
                if !entry.children.isEmpty {
                    Button { isExpanded.toggle() } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .frame(width: 14, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(isExpanded ? "收起 \(entry.title) 子目录" : "展开 \(entry.title) 子目录")
                } else if edit == nil {
                    Color.clear.frame(width: 14, height: 24).accessibilityHidden(true)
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
                if let edit {
                    Button(action: edit) {
                        Image(systemName: "pencil")
                            .font(.caption)
                            .frame(width: 22, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("编辑 \(entry.title)")
                    .help("编辑章节")
                    .disabled(editing)
                }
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
