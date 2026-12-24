import Foundation
import Observation
import PDFKit

@MainActor @Observable
final class ImmersiveEngine {
    private(set) var pages: [Int: [ImmersiveBlock]] = [:]
    private(set) var progress = ""
    private(set) var prefetchProgress = ""
    private(set) var hasFailures = false

    private struct Configuration: Equatable {
        let documentID: UUID
        let providers: [TranslationProvider]
        let settings: [TranslationSettings]
        let direction: TranslationDirection
        let doubaoRevision: Int?
    }

    private struct Request {
        let id: UUID
        let configuration: Configuration
        let page: Int
        let block: Int
        let task: Task<Void, Never>
    }

    @ObservationIgnored private var configuration: Configuration?
    @ObservationIgnored private var cache: [Int: [ImmersiveBlock]] = [:]
    @ObservationIgnored private var recency: [Int] = []
    @ObservationIgnored private var visible: [Int] = []
    @ObservationIgnored private var prefetch = false
    @ObservationIgnored private var active: [TranslationProvider: Request] = [:]
    @ObservationIgnored private var focusTask: Task<Void, Never>?
    @ObservationIgnored private weak var model: ReaderModel?
    typealias Progress = @MainActor @Sendable (String) -> Void
    @ObservationIgnored private let translate: @MainActor (String, TranslationProvider, TranslationSettings, TranslationDirection, DoubaoSession, @escaping Progress) async throws -> String
    @ObservationIgnored private let readBlocks: @MainActor (PDFPage, Int) -> [ImmersiveBlock]

    init() {
        translate = { text, provider, settings, direction, session, progress in
            try await TranslationAPI.translate(text, using: provider, settings: settings, direction: direction,
                                               doubaoSession: session, onProgress: progress)
        }
        readBlocks = { page, limit in ImmersiveText.blocks(page: page, limit: limit) }
    }

    init(readBlocks: @escaping @MainActor (PDFPage, Int) -> [ImmersiveBlock],
         translate: @escaping @MainActor (String, TranslationProvider, TranslationSettings, TranslationDirection, DoubaoSession, @escaping Progress) async throws -> String) {
        self.readBlocks = readBlocks
        self.translate = translate
    }

    func focus(model: ReaderModel, visible: [Int], providers: [TranslationProvider], prefetch: Bool) {
        let providers = Array(providers.prefix(2)).reduce(into: [TranslationProvider]()) { result, provider in
            if !result.contains(provider) { result.append(provider) }
        }
        let settings = providers.map { model.pageSettings(for: $0) }
        let next = Configuration(documentID: model.documentID, providers: providers, settings: settings,
                                 direction: model.translationDirection,
                                 doubaoRevision: providers.contains(where: \.requiresSignIn) ? model.doubaoSession.revision : nil)
        let ordered = visible.reduce(into: [Int]()) { result, page in
            if (0..<model.pageCount).contains(page), !result.contains(page) { result.append(page) }
        }
        let changed = configuration != next || self.visible != ordered || self.prefetch != prefetch
        self.model = model
        guard changed else { return }
        focusTask?.cancel()
        focusTask = nil
        if configuration != next {
            cancelRequests()
            cache.removeAll()
            recency.removeAll()
        } else {
            var retained = Set(ordered)
            if prefetch, let first = ordered.first, first + 1 < model.pageCount { retained.insert(first + 1) }
            for request in active.values where !retained.contains(request.page) { request.task.cancel() }
        }
        configuration = next
        self.visible = ordered
        self.prefetch = prefetch
        publish()
        guard !ordered.isEmpty else { return }
        focusTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(140)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.focusTask = nil
            self.prepareVisible()
            self.pump()
        }
    }

    func retry() {
        guard let configuration, !configuration.providers.isEmpty else { return }
        for page in visible {
            guard var blocks = cache[page] else { continue }
            for index in blocks.indices where blocks[index].error != nil {
                blocks[index].error = nil
                blocks[index].partial = nil
            }
            cache[page] = blocks
        }
        let pending = visible.reduce(0) { count, page in
            count + (cache[page]?.indices.filter { index in
                guard let block = cache[page]?[index] else { return false }
                return block.translation == nil && block.error == nil &&
                    !active.values.contains { $0.configuration == configuration && !$0.task.isCancelled && $0.page == page && $0.block == index }
            }.count ?? 0)
        }
        let free = configuration.providers.filter { active[$0] == nil }.count
        if pending > free {
            for request in active.values.filter({ !visible.contains($0.page) }).prefix(pending - free) {
                request.task.cancel()
            }
        }
        prepareVisible()
        pump()
    }

    func stop() {
        focusTask?.cancel()
        focusTask = nil
        cancelRequests()
        visible = []
        model = nil
        pages = [:]
        progress = ""
        prefetchProgress = ""
        hasFailures = false
    }

    private func cancelRequests() {
        for request in active.values { request.task.cancel() }
    }

    private func prepare(_ index: Int) {
        if cache[index] != nil {
            recency.removeAll { $0 == index }
            recency.append(index)
            return
        }
        guard let model, let page = model.document?.page(at: index), let configuration else { return }
        let limit = configuration.providers.map { provider in
            min(provider.maximumLength, provider == .niuTrans ? 1_666 : provider == .baidu ? 2_000 : provider.maximumLength)
        }.min() ?? 1_800
        var blocks = readBlocks(page, limit)
        if configuration.providers.isEmpty {
            for index in blocks.indices { blocks[index].error = "没有可用的翻译服务。" }
        }
        cache[index] = blocks
        recency.append(index)
    }

    private func prepareVisible() {
        for page in visible { prepare(page) }
    }

    private func pump() {
        guard focusTask == nil, let model, let configuration, !visible.isEmpty else { publish(); return }
        var candidates = visible
        if prefetch, let first = visible.first, first + 1 < model.pageCount {
            let next = first + 1
            prepare(next)
            if !candidates.contains(next) { candidates.append(next) }
        }
        for provider in configuration.providers where active[provider] == nil {
            guard active.count < 2 else { break }
            let pending = candidates.lazy.compactMap { page -> (Int, Int)? in
                guard let blocks = self.cache[page], let index = blocks.indices.first(where: { index in
                    blocks[index].translation == nil && blocks[index].error == nil &&
                    !self.active.values.contains { $0.configuration == configuration && !$0.task.isCancelled && $0.page == page && $0.block == index }
                }) else { return nil }
                return (page, index)
            }.first
            guard let (page, index) = pending, let text = cache[page]?[index].text,
                  let providerIndex = configuration.providers.firstIndex(of: provider) else { continue }
            let id = UUID()
            let settings = configuration.settings[providerIndex]
            let direction = configuration.direction
            let session = model.doubaoSession
            let task = Task { [weak self] in
                guard let self else { return }
                do {
                    try Task.checkCancellation()
                    let result = try await self.translate(text, provider, settings, direction, session) { [weak self] partial in
                        guard let self, !Task.isCancelled, let request = self.active[provider],
                              request.id == id, !request.task.isCancelled, request.configuration == self.configuration else { return }
                        self.cache[page]?[index].partial = partial
                        if self.visible.contains(page) { self.publish() }
                    }
                    self.finish(provider: provider, id: id, result: .success(result), cancelled: Task.isCancelled)
                } catch {
                    self.finish(provider: provider, id: id, result: .failure(error), cancelled: Task.isCancelled)
                }
            }
            active[provider] = Request(id: id, configuration: configuration, page: page, block: index, task: task)
        }
        trim()
        publish()
    }

    private func finish(provider: TranslationProvider, id: UUID, result: Result<String, Error>, cancelled: Bool) {
        guard let request = active[provider], request.id == id else { return }
        active[provider] = nil
        guard request.configuration == configuration, var blocks = cache[request.page], blocks.indices.contains(request.block) else {
            pump()
            return
        }
        if cancelled {
            blocks[request.block].partial = nil
        } else {
            switch result {
            case .success(let text):
                blocks[request.block].partial = nil
                blocks[request.block].translation = text
            case .failure(let error): blocks[request.block].error = TranslationAPI.message(for: error, provider: provider)
            }
        }
        cache[request.page] = blocks
        pump()
    }

    private func trim() {
        let protected = Set(visible + active.values.map(\.page))
        while recency.count > 12, let index = recency.firstIndex(where: { !protected.contains($0) }) {
            let page = recency.remove(at: index)
            cache[page] = nil
        }
    }

    private func publish() {
        pages = Dictionary(uniqueKeysWithValues: visible.compactMap { page in cache[page].map { (page, $0) } })
        hasFailures = pages.values.contains { blocks in blocks.contains { $0.error != nil } }
        prefetchProgress = ""
        if prefetch, let current = visible.first, let next = cache[current + 1] {
            let translated = next.filter { $0.translation != nil }.count
            let state: String
            if next.isEmpty { state = "无可翻译文字" }
            else if next.contains(where: { $0.error != nil }) { state = "预翻译未完成" }
            else if translated == next.count { state = "已就绪" }
            else { state = "预翻译中 \(translated) / \(next.count)" }
            prefetchProgress = "第 \(current + 2) 页 · \(state)"
        }
        guard let page = visible.first, let blocks = cache[page] else {
            progress = visible.isEmpty ? "" : "准备中"
            return
        }
        let done = blocks.filter { $0.translation != nil || $0.error != nil }.count
        if blocks.isEmpty { progress = "本页没有可翻译的文字" }
        else if hasFailures { progress = pages.values.joined().compactMap(\.error).first ?? "部分内容翻译失败" }
        else if done == blocks.count { progress = "" }
        else { progress = "翻译中 \(done) / \(blocks.count)" }
    }
}
