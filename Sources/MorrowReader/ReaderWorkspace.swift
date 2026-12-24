import Foundation
import Observation

struct ReaderTab: Identifiable {
    let id = UUID()
    let url: URL?
    let reader: ReaderModel
    let fileDigest: Data?

    @MainActor var title: String { url?.lastPathComponent ?? reader.title }
    @MainActor var tooltip: String { url?.path ?? title }
}

@MainActor @Observable
final class ReaderWorkspace {
    private struct TabSession: Codable {
        let paths: [String]
        let selectedPath: String?
    }

    private struct SavedCustomOutline: Codable {
        let fileDigest: Data
        let chapters: [CustomOutlineChapter]
    }

    private static let recentPDFsKey = "recentPDFPaths"
    private static let recentPDFLimit = 10
    private static let readingPositionsKey = "pdfReadingPositions"
    private static let tabSessionKey = "pdfTabSession"
    private static let customOutlinesKey = "pdfCustomOutlines"
    private static let translationDirectionKey = "translationDirection"
    private(set) var tabs: [ReaderTab] = []
    private(set) var selectedID: ReaderTab.ID?
    private(set) var recentPDFs: [URL]
    private let emptyReader: ReaderModel
    private let recentDefaults: UserDefaults?
    @ObservationIgnored private var readingPositions: [String: SavedPDFViewport] = [:]
    @ObservationIgnored private var customOutlines: [String: SavedCustomOutline] = [:]
    @ObservationIgnored private var hasOpenedInitialTabs = false

    init(translationProvider: TranslationProvider = .bilibili, approvedProviders: Set<TranslationProvider> = [],
         translationSettings: TranslationSettings = .init(), recentDefaults: UserDefaults? = nil) {
        self.recentDefaults = recentDefaults
        let paths = recentDefaults?.stringArray(forKey: Self.recentPDFsKey) ?? []
        recentPDFs = paths.filter { $0.hasPrefix("/") }.prefix(Self.recentPDFLimit).map { URL(fileURLWithPath: $0) }
        if let data = recentDefaults?.data(forKey: Self.readingPositionsKey) {
            readingPositions = (try? JSONDecoder().decode([String: SavedPDFViewport].self, from: data)) ?? [:]
        }
        if let data = recentDefaults?.data(forKey: Self.customOutlinesKey) {
            customOutlines = (try? JSONDecoder().decode([String: SavedCustomOutline].self, from: data)) ?? [:]
        }
        emptyReader = ReaderModel(translationProvider: translationProvider, approvedProviders: approvedProviders,
                                  translationSettings: translationSettings,
                                  translationDirection: recentDefaults?.string(forKey: Self.translationDirectionKey)
                                      .flatMap(TranslationDirection.init(rawValue:)) ?? .automaticToChinese)
    }

    var activeTab: ReaderTab? { tabs.first { $0.id == selectedID } }
    var activeReader: ReaderModel { activeTab?.reader ?? emptyReader }

    func setTranslationDirection(_ direction: TranslationDirection) {
        activeReader.useTranslationDirection(direction)
        recentDefaults?.set(direction.rawValue, forKey: Self.translationDirectionKey)
    }

    func openInitialTabs() {
        guard !hasOpenedInitialTabs else { return }
        if let failures = restoreTabSession() {
            reportOpenFailures(failures)
        } else if tabs.isEmpty {
            openSample()
        }
    }

    func openSample() {
        if let sample = tabs.first(where: { $0.url == nil }) {
            select(sample.id)
            return
        }
        let reader = makeReader()
        reader.openSample()
        if reader.document != nil {
            let tab = ReaderTab(url: nil, reader: reader, fileDigest: nil)
            tabs.append(tab)
            select(tab.id)
        } else {
            activeReader.errorMessage = reader.errorMessage
        }
    }

    func open(_ urls: [URL]) {
        let restoreFailures = restoreTabSession() ?? []
        let opened = loadFiles(urls, recordInHistory: true)
        if let id = opened.lastOpened { select(id) }
        reportOpenFailures(restoreFailures + opened.failures)
    }

    private func loadFiles(_ urls: [URL], recordInHistory: Bool) -> (lastOpened: ReaderTab.ID?, failures: [String]) {
        var failures: [String] = []
        var lastOpened: ReaderTab.ID?
        for url in urls {
            let location = url.standardizedFileURL.resolvingSymlinksInPath()
            if let existing = tabs.first(where: { $0.url == location }) {
                if recordInHistory, existing.reader.document != nil { recordRecentPDF(location) }
                lastOpened = existing.id
                continue
            }
            let reader = makeReader()
            let fileDigest = reader.open(url: url)
            if let error = reader.errorMessage, reader.passwordTitle == nil {
                failures.append("\(url.lastPathComponent) · \(error)")
                continue
            }
            let tab = ReaderTab(url: location, reader: reader, fileDigest: fileDigest)
            tabs.append(tab)
            restoreOpenedFile(tab, recordInHistory: recordInHistory)
            lastOpened = tab.id
        }
        return (lastOpened, failures)
    }

    private func reportOpenFailures(_ failures: [String]) {
        if !failures.isEmpty { activeReader.errorMessage = failures.joined(separator: "\n") }
    }

    func select(_ id: ReaderTab.ID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        if selectedID != id {
            let previous = activeReader
            previous.immersiveEngine.stop()
            previous.controls.dismissSearch()
            saveActivePresentation()
            tab.reader.syncTranslationPreferences(from: previous)
            selectedID = id
        }
        saveTabSession()
    }

    func cycle(_ offset: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == selectedID }) else { return }
        let next = (index + offset % tabs.count + tabs.count) % tabs.count
        select(tabs[next].id)
    }

    func close(_ id: ReaderTab.ID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        if selectedID == id { saveActivePresentation() }
        let closing = tabs[index].reader
        closing.immersiveEngine.stop()
        closing.cancelOutlineGeneration()
        closing.onCustomOutlineChange = nil
        tabs.remove(at: index)
        defer { saveTabSession() }
        guard selectedID == id else { return }
        let next = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)]
        if next == nil { closing.immersive.enabled = false }
        (next?.reader ?? emptyReader).syncTranslationPreferences(from: closing)
        selectedID = next?.id
        if let error = closing.errorMessage { activeReader.errorMessage = error }
    }

    func cancelUnlock(_ id: ReaderTab.ID?) {
        guard let tab = tabs.first(where: { $0.id == id }), tab.reader.passwordTitle != nil else { return }
        tab.reader.cancelUnlock()
        close(tab.id)
    }

    func unlock(_ id: ReaderTab.ID?, with password: String) {
        guard let tab = tabs.first(where: { $0.id == id }), tab.reader.passwordTitle != nil else { return }
        tab.reader.unlock(with: password)
        restoreOpenedFile(tab, recordInHistory: true)
    }

    func clearRecentPDFs() {
        recentPDFs = []
        recentDefaults?.removeObject(forKey: Self.recentPDFsKey)
    }

    func saveActivePresentation() {
        guard let tab = activeTab else { return }
        tab.reader.rememberPresentation()
        guard let path = tab.url?.path, let document = tab.reader.document,
              let position = tab.reader.readingPosition,
              let viewport = SavedPDFViewport(position: position, document: document) else { return }
        readingPositions[path] = viewport
        if let recentDefaults, let data = try? JSONEncoder().encode(readingPositions) {
            recentDefaults.set(data, forKey: Self.readingPositionsKey)
        }
    }

    private func restoreTabSession() -> [String]? {
        guard !hasOpenedInitialTabs else { return nil }
        hasOpenedInitialTabs = true
        guard let data = recentDefaults?.data(forKey: Self.tabSessionKey),
              let session = try? JSONDecoder().decode(TabSession.self, from: data) else { return nil }

        let urls = session.paths.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0) }
        let opened = loadFiles(urls, recordInHistory: false)
        let selected = session.selectedPath.flatMap { path in tabs.first { $0.url?.path == path } } ?? tabs.first
        if let selected { select(selected.id) } else { saveTabSession() }
        return opened.failures
    }

    private func saveTabSession() {
        guard let recentDefaults else { return }
        let session = TabSession(paths: tabs.compactMap { $0.url?.path }, selectedPath: activeTab?.url?.path)
        // Keep showing the introductory sample until a file session has been created.
        guard !session.paths.isEmpty || recentDefaults.data(forKey: Self.tabSessionKey) != nil else { return }
        if let data = try? JSONEncoder().encode(session) { recentDefaults.set(data, forKey: Self.tabSessionKey) }
    }

    private func restoreOpenedFile(_ tab: ReaderTab, recordInHistory: Bool) {
        guard let url = tab.url, tab.reader.document != nil else { return }
        if let viewport = readingPositions[url.path] { tab.reader.restorePresentation(viewport) }
        restoreCustomOutline(for: tab, at: url.path)
        if recordInHistory { recordRecentPDF(url) }
    }

    private func restoreCustomOutline(for tab: ReaderTab, at path: String) {
        guard let fileDigest = tab.fileDigest else { return }
        if let saved = customOutlines[path], saved.fileDigest == fileDigest {
            tab.reader.restoreCustomOutline(saved.chapters)
        }
        tab.reader.onCustomOutlineChange = { [weak self] chapters in
            let outline = chapters.isEmpty ? nil : SavedCustomOutline(fileDigest: fileDigest, chapters: chapters)
            self?.saveCustomOutline(outline, at: path)
        }
    }

    private func saveCustomOutline(_ outline: SavedCustomOutline?, at path: String) {
        customOutlines[path] = outline
        if let recentDefaults, let data = try? JSONEncoder().encode(customOutlines) {
            recentDefaults.set(data, forKey: Self.customOutlinesKey)
        }
    }

    private func recordRecentPDF(_ url: URL) {
        guard url != recentPDFs.first else { return }
        let previous = recentPDFs.filter { $0 != url }
        recentPDFs = [url] + previous.prefix(Self.recentPDFLimit - 1)
        recentDefaults?.set(recentPDFs.map(\.path), forKey: Self.recentPDFsKey)
    }

    private func makeReader() -> ReaderModel {
        let reader = activeReader
        return ReaderModel(translationProvider: reader.translationProvider, approvedProviders: reader.approvedProviders,
                           translationSettings: reader.translationSettings, translationDirection: reader.translationDirection,
                           immersive: reader.immersive)
    }
}
