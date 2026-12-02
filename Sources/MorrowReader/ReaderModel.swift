import Foundation
import Observation
import PDFKit

struct ReaderSelection: Hashable {
    let text: String
    let page: Int

    init?(text: String, page: Int) {
        let text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return nil }
        self.text = text
        self.page = page
    }
}

struct TranslationRequest: Identifiable {
    let id = UUID()
    let selection: ReaderSelection
    let provider: TranslationProvider
    let settings: TranslationSettings
}

enum TranslationState: Equatable {
    case idle
    case loading
    case translated(String)
    case failed(String)
}

struct OutlineEntry: Identifiable {
    let id: String
    let title: String
    let page: Int?
    let destination: PDFDestination?
    let children: [OutlineEntry]

    static func entries(in document: PDFDocument) -> [Self] {
        guard let root = document.outlineRoot else { return [] }
        return children(of: root, in: document, prefix: "")
    }

    private static func children(of parent: PDFOutline, in document: PDFDocument, prefix: String) -> [Self] {
        (0..<parent.numberOfChildren).compactMap { index in
            guard let item = parent.child(at: index) else { return nil }
            let id = "\(prefix).\(index)"
            let destination = item.destination ?? (item.action as? PDFActionGoTo)?.destination
            let page = destination?.page.map { document.index(for: $0) }.flatMap {
                (0..<document.pageCount).contains($0) ? $0 : nil
            }
            let children = children(of: item, in: document, prefix: id)
            let label = item.label?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Self(
                id: id,
                title: label.flatMap { $0.isEmpty ? nil : $0 } ?? "未命名章节",
                page: page,
                destination: page == nil ? nil : destination,
                children: children
            )
        }
    }
}

@MainActor @Observable
final class ReaderModel {
    @ObservationIgnored let controls = PDFControls()
    private(set) var document: PDFDocument?
    private(set) var documentID = UUID()
    private(set) var title = "Morrow Reader"
    private(set) var outline: [OutlineEntry] = []
    private(set) var selection: ReaderSelection?
    private(set) var request: TranslationRequest?
    private(set) var translation: TranslationState = .idle
    private(set) var translationProvider: TranslationProvider
    private(set) var approvedProviders: Set<TranslationProvider>
    private(set) var translationSettings: TranslationSettings
    private(set) var isSample = false
    var page = 0
    var zoom = 1.0
    var errorMessage: String?
    var passwordTitle: String?
    private(set) var passwordError: String?
    @ObservationIgnored private var lockedDocument: PDFDocument?
    @ObservationIgnored private(set) var readingPosition: PDFReadingPosition?

    var pageCount: Int { document?.pageCount ?? 0 }
    var isTranslationEnabled: Bool { approvedProviders.contains(translationProvider) && isTranslationConfigured }
    var isTranslationConfigured: Bool { (try? TranslationAdapters.validate(translationSettings, for: translationProvider)) != nil }
    static let sampleSentence = "Reading is a way of paying attention."

    init(translationProvider: TranslationProvider = .bilibili, approvedProviders: Set<TranslationProvider> = [],
         translationSettings: TranslationSettings = .init()) {
        self.translationProvider = translationProvider
        self.approvedProviders = approvedProviders
        self.translationSettings = translationSettings
    }

    func openSample() {
        guard let url = Bundle.module.url(forResource: "Reading Sample", withExtension: "pdf"),
              let sample = PDFDocument(url: url) else {
            errorMessage = "找不到示例 PDF。"
            return
        }
        install(sample, title: "Reading Sample.pdf", sample: true)
        selection = ReaderSelection(text: Self.sampleSentence, page: 0)
        translation = .translated("阅读是一种留心体察的方式。")
    }

    func open(url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            open(data: try Data(contentsOf: url), title: url.lastPathComponent)
        } catch {
            errorMessage = "无法读取该文件。请检查文件是否仍可访问。"
        }
    }

    func open(data: Data, title: String) {
        guard let document = PDFDocument(data: data) else {
            errorMessage = "无法打开这个 PDF。请选择有效的 PDF 文件。"
            return
        }
        if document.isLocked {
            lockedDocument = document
            passwordTitle = title
            passwordError = nil
            return
        }
        install(document, title: title)
    }

    func unlock(with password: String) {
        guard let lockedDocument, let passwordTitle else { return }
        guard lockedDocument.unlock(withPassword: password) else {
            passwordError = "密码错误，请重试。"
            return
        }
        install(lockedDocument, title: passwordTitle)
    }

    func cancelUnlock() {
        lockedDocument = nil
        passwordTitle = nil
        passwordError = nil
    }

    private func install(_ document: PDFDocument, title: String, sample: Bool = false) {
        guard document.pageCount > 0 else {
            errorMessage = "这个 PDF 没有可阅读的页面。"
            cancelUnlock()
            return
        }
        cancelUnlock()
        self.document = document
        documentID = UUID()
        readingPosition = nil
        self.title = title
        outline = OutlineEntry.entries(in: document)
        page = 0
        isSample = sample
        select(nil, page: 0)
    }

    func rememberPresentation() {
        guard let view = controls.view, let document, view.document === document,
              (view as? ReaderPDFView)?.positionToRestore == nil else { return }
        readingPosition = PDFReadingPosition(view: view)
    }

    func restorePresentation(_ saved: SavedPDFViewport) {
        guard let document, saved.pageIndex >= 0, saved.scale.isFinite, saved.scale > 0,
              saved.point.x.isFinite, saved.point.y.isFinite else { return }
        let index = min(saved.pageIndex, document.pageCount - 1)
        guard let restoredPage = document.page(at: index) else { return }
        let position = PDFReadingPosition(saved: saved, page: restoredPage, usePageStart: index != saved.pageIndex)
        readingPosition = position
        page = index
        zoom = position.scale
    }

    func syncTranslationPreferences(from reader: ReaderModel) {
        let changedService = translationProvider != reader.translationProvider || translationSettings != reader.translationSettings
        let wasEnabled = isTranslationEnabled
        translationProvider = reader.translationProvider
        translationSettings = reader.translationSettings
        approvedProviders = reader.approvedProviders
        if changedService || isTranslationEnabled != wasEnabled { retryTranslation() }
    }

    func select(_ text: String?, page: Int) {
        let newSelection = text.flatMap { ReaderSelection(text: $0, page: page) }
        guard newSelection != selection else { return }
        selection = newSelection
        retryTranslation()
    }

    func useTranslationProvider(_ provider: TranslationProvider, settings: TranslationSettings = .init()) {
        guard provider != translationProvider else { return }
        translationSettings = settings
        translationProvider = provider
        retryTranslation()
    }

    func setTranslationSettings(_ settings: TranslationSettings) {
        guard settings != translationSettings else { return }
        if settings.endpoint(for: translationProvider) != translationSettings.endpoint(for: translationProvider) {
            approvedProviders.remove(translationProvider)
        }
        translationSettings = settings
        retryTranslation()
    }

    func enableTranslation() {
        guard isTranslationConfigured else { return }
        approvedProviders.insert(translationProvider)
        retryTranslation()
    }

    func retryTranslation() {
        guard isTranslationEnabled, let selection else {
            request = nil
            translation = .idle
            return
        }
        request = TranslationRequest(selection: selection, provider: translationProvider, settings: translationSettings)
        translation = .loading
    }

    func resolve(_ text: String, for id: TranslationRequest.ID) {
        guard request?.id == id else { return }
        translation = .translated(text)
    }

    func fail(_ message: String, for id: TranslationRequest.ID) {
        guard request?.id == id else { return }
        translation = .failed(message)
    }
}
