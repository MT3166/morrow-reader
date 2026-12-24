import AppKit
import CryptoKit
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
    let direction: TranslationDirection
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
    let immersiveViewport = ImmersiveViewport()
    let immersiveEngine = ImmersiveEngine()
    let immersive: ImmersiveSession
    var isImmersive: Bool { immersive.enabled && document != nil }
    let doubaoSession: DoubaoSession
    @ObservationIgnored private let pageThumbnails: NSCache<NSNumber, NSImage> = {
        let cache = NSCache<NSNumber, NSImage>()
        cache.countLimit = 64
        return cache
    }()
    private(set) var document: PDFDocument?
    private(set) var documentID = UUID()
    private(set) var title = "Morrow Reader"
    private(set) var outline: [OutlineEntry] = []
    private(set) var customOutline: [CustomOutlineChapter] = []
    private(set) var isGeneratingOutline = false
    private(set) var foundNoOutlineChapters = false
    @ObservationIgnored var onCustomOutlineChange: (([CustomOutlineChapter]) -> Void)?
    @ObservationIgnored private var outlineGeneration: Task<Bool, Never>?
    private(set) var selection: ReaderSelection?
    private(set) var request: TranslationRequest?
    private(set) var translation: TranslationState = .idle
    private(set) var partialTranslation: String?
    private(set) var translationProvider: TranslationProvider
    private(set) var approvedProviders: Set<TranslationProvider>
    private(set) var translationSettings: TranslationSettings
    private(set) var translationDirection: TranslationDirection
    @ObservationIgnored private var doubaoTranslationRevision: Int?
    private(set) var isSample = false
    var page = 0
    var zoom = 1.0
    var errorMessage: String?
    var passwordTitle: String?
    private(set) var passwordError: String?
    @ObservationIgnored private var lockedDocument: PDFDocument?
    @ObservationIgnored private(set) var readingPosition: PDFReadingPosition?

    var pageCount: Int { document?.pageCount ?? 0 }
    var canCustomizeOutline: Bool { document != nil && (outline.isEmpty || !customOutline.isEmpty) }
    var isTranslationEnabled: Bool { approvedProviders.contains(translationProvider) && isTranslationConfigured }
    var isTranslationConfigured: Bool {
        if translationProvider.requiresSignIn { return doubaoSession.isSignedIn }
        return (try? TranslationAdapters.validate(translationSettings, for: translationProvider)) != nil
    }
    static let sampleSentence = "Reading is a way of paying attention."

    init(translationProvider: TranslationProvider = .bilibili, approvedProviders: Set<TranslationProvider> = [],
         translationSettings: TranslationSettings = .init(), translationDirection: TranslationDirection = .automaticToChinese,
         doubaoSession: DoubaoSession = .shared, immersive: ImmersiveSession = ImmersiveSession()) {
        self.immersive = immersive
        self.translationProvider = translationProvider
        self.approvedProviders = approvedProviders
        self.translationSettings = translationSettings
        self.translationDirection = translationDirection
        self.doubaoSession = doubaoSession
    }

    func openSample() {
        guard let url = ReaderResources.url(forResource: "Reading Sample", withExtension: "pdf"),
              let sample = PDFDocument(url: url) else {
            errorMessage = "找不到示例 PDF。"
            return
        }
        install(sample, title: "Reading Sample.pdf", sample: true)
        if translationDirection == .automaticToChinese || translationDirection == .englishToChinese {
            selection = ReaderSelection(text: Self.sampleSentence, page: 0)
            translation = .translated("阅读是一种留心体察的方式。")
        }
    }

    func open(url: URL) -> Data? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            open(data: data, title: url.lastPathComponent)
            return Data(SHA256.hash(data: data))
        } catch {
            errorMessage = "无法读取该文件。请检查文件是否仍可访问。"
            return nil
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
        cancelOutlineGeneration()
        self.document = document
        pageThumbnails.removeAllObjects()
        documentID = UUID()
        readingPosition = nil
        self.title = title
        outline = OutlineEntry.entries(in: document)
        customOutline = []
        foundNoOutlineChapters = false
        page = 0
        isSample = sample
        select(nil, page: 0)
    }

    func thumbnail(for index: Int) -> NSImage? {
        guard (0..<pageCount).contains(index) else { return nil }
        let key = NSNumber(value: index)
        if let image = pageThumbnails.object(forKey: key) { return image }
        guard let page = document?.page(at: index) else { return nil }
        let image = page.thumbnail(of: NSSize(width: 352, height: 384), for: .cropBox)
        pageThumbnails.setObject(image, forKey: key)
        return image
    }

    @discardableResult
    func generateCustomOutline(replacingExisting: Bool = false) -> Task<Bool, Never>? {
        guard canCustomizeOutline, customOutline.isEmpty || replacingExisting, !isGeneratingOutline,
              let document else { return nil }
        let installedID = documentID
        foundNoOutlineChapters = false
        isGeneratingOutline = true
        let generation = Task { [weak self] in
            let chapters = await ChapterDetector.detect(in: document)
            guard let self, documentID == installedID, !Task.isCancelled else { return false }
            outlineGeneration = nil
            isGeneratingOutline = false
            foundNoOutlineChapters = chapters.isEmpty
            if !chapters.isEmpty { setCustomOutline(chapters, save: true) }
            return !chapters.isEmpty
        }
        outlineGeneration = generation
        return generation
    }

    func cancelOutlineGeneration() {
        outlineGeneration?.cancel()
        outlineGeneration = nil
        isGeneratingOutline = false
    }

    func saveCustomChapter(title: String, pageIndex: Int, replacing id: UUID? = nil) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canCustomizeOutline, !isGeneratingOutline, !title.isEmpty, (0..<pageCount).contains(pageIndex) else { return }
        var chapters = customOutline
        if let id {
            guard let index = chapters.firstIndex(where: { $0.id == id }) else { return }
            if chapters[index].pageIndex != pageIndex { chapters[index].point = nil }
            chapters[index].title = title
            chapters[index].pageIndex = pageIndex
        } else {
            chapters.append(CustomOutlineChapter(title: title, pageIndex: pageIndex))
        }
        setCustomOutline(chapters, save: true)
        foundNoOutlineChapters = false
    }

    func removeCustomChapter(id: UUID) {
        guard !isGeneratingOutline, customOutline.contains(where: { $0.id == id }) else { return }
        setCustomOutline(customOutline.filter { $0.id != id }, save: true)
    }

    func restoreCustomOutline(_ chapters: [CustomOutlineChapter]) {
        guard canCustomizeOutline else { return }
        setCustomOutline(chapters.filter { (0..<pageCount).contains($0.pageIndex) }, save: false)
    }

    private func setCustomOutline(_ chapters: [CustomOutlineChapter], save: Bool) {
        guard let document else { return }
        customOutline = chapters.sorted { $0.pageIndex < $1.pageIndex }
        outline = customOutline.compactMap { $0.entry(in: document) }
        if save { onCustomOutlineChange?(customOutline) }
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
        let changedPreferences = translationProvider != reader.translationProvider || translationSettings != reader.translationSettings ||
            translationDirection != reader.translationDirection
        let wasEnabled = isTranslationEnabled
        translationProvider = reader.translationProvider
        translationSettings = reader.translationSettings
        approvedProviders = reader.approvedProviders
        translationDirection = reader.translationDirection
        if changedPreferences || isTranslationEnabled != wasEnabled { retryTranslation() }
        else { refreshDoubaoTranslation() }
    }

    func useTranslationDirection(_ direction: TranslationDirection) {
        guard direction != translationDirection else { return }
        translationDirection = direction
        retryTranslation()
    }

    func select(_ text: String?, page: Int) {
        let newSelection = text.flatMap { ReaderSelection(text: $0, page: page) }
        guard newSelection != selection else { return }
        selection = newSelection
        retryTranslation()
    }

    func useTranslationProvider(_ provider: TranslationProvider, settings: TranslationSettings = .init()) {
        guard provider != translationProvider else { return }
        if immersive.secondary == provider { immersive.selectSecondary(nil) }
        translationSettings = settings
        translationProvider = provider
        retryTranslation()
    }

    func setTranslationSettings(_ settings: TranslationSettings) {
        guard settings != translationSettings else { return }
        if settings.endpoint(for: translationProvider) != translationSettings.endpoint(for: translationProvider) {
            approvedProviders.remove(translationProvider)
            immersive.revoke(translationProvider)
        }
        translationSettings = settings
        retryTranslation()
    }

    func applyConfiguration(_ settings: TranslationSettings, for provider: TranslationProvider) {
        if provider == translationProvider {
            setTranslationSettings(settings)
        } else if provider == immersive.secondary {
            if settings.endpoint(for: provider) != immersive.secondarySettings.endpoint(for: provider) {
                approvedProviders.remove(provider)
            }
            immersive.selectSecondary(provider, settings: settings)
        }
    }

    func enableTranslation() {
        guard isTranslationConfigured else { return }
        approvedProviders.insert(translationProvider)
        retryTranslation()
    }

    func refreshDoubaoTranslation() {
        if translationProvider.requiresSignIn, doubaoTranslationRevision != doubaoSession.revision {
            retryTranslation()
        }
    }

    func retryTranslation() {
        partialTranslation = nil
        if translationProvider.requiresSignIn { doubaoTranslationRevision = doubaoSession.revision }
        guard isTranslationEnabled, let selection else {
            request = nil
            translation = .idle
            return
        }
        request = TranslationRequest(selection: selection, provider: translationProvider, settings: translationSettings,
                                     direction: translationDirection)
        translation = .loading
    }

    func preview(_ text: String, for id: TranslationRequest.ID) {
        guard request?.id == id, translation == .loading, !isImmersive else { return }
        partialTranslation = text
    }

    func resolve(_ text: String, for id: TranslationRequest.ID) {
        guard request?.id == id else { return }
        partialTranslation = nil
        translation = .translated(text)
    }

    func fail(_ message: String, for id: TranslationRequest.ID) {
        guard request?.id == id else { return }
        translation = .failed(message)
    }
}
