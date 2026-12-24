import AppKit
import Observation
import PDFKit
import SwiftUI

struct PDFCanvas: NSViewRepresentable {
    var model: ReaderModel
    var controls: PDFControls

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> ReaderPDFView {
        let view = ReaderPDFView()
        view.displayMode = .singlePageContinuous
        view.displayBox = .cropBox
        view.displayDirection = .vertical
        view.displaysPageBreaks = true
        view.pageBreakMargins = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)
        view.minScaleFactor = PDFControls.minimumZoom
        view.maxScaleFactor = PDFControls.maximumZoom
        view.backgroundColor = .underPageBackgroundColor
        view.setAccessibilityLabel("PDF 原文")
        view.controls = controls
        controls.view = view
        context.coordinator.connect(to: view)
        return view
    }

    func updateNSView(_ view: ReaderPDFView, context: Context) {
        if context.coordinator.documentID != model.documentID {
            context.coordinator.installDocument(in: view)
        }
        if model.isImmersive { context.coordinator.scheduleViewportRefresh() }
    }

    static func dismantleNSView(_ view: ReaderPDFView, coordinator: Coordinator) {
        view.stopWheelMonitor()
        coordinator.disconnect(from: view)
        NotificationCenter.default.removeObserver(coordinator)
    }

    @MainActor
    final class Coordinator: NSObject {
        let model: ReaderModel
        private weak var view: PDFView?
        private(set) var documentID: UUID?
        private var installing = false
        private weak var observedClip: NSClipView?
        private var refreshScheduled = false

        init(model: ReaderModel) { self.model = model }

        func connect(to view: PDFView) {
            self.view = view
            if let readerView = view as? ReaderPDFView {
                model.immersiveViewport.connect(readerView)
                readerView.viewportDidChange = { [weak self] in self?.scheduleViewportRefresh() }
            }
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: view)
            center.addObserver(self, selector: #selector(statusChanged), name: .PDFViewPageChanged, object: view)
            center.addObserver(self, selector: #selector(statusChanged), name: .PDFViewScaleChanged, object: view)
        }

        func disconnect(from view: ReaderPDFView) {
            view.viewportDidChange = nil
            let viewport = model.immersiveViewport
            Task { @MainActor in viewport.disconnect(view) }
        }

        private func observeScroll(in view: ReaderPDFView) {
            guard let clip = view.documentView?.enclosingScrollView?.contentView,
                  clip !== observedClip else { return }
            if let observedClip {
                NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: observedClip)
            }
            observedClip = clip
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(viewportChanged),
                                                   name: NSView.boundsDidChangeNotification, object: clip)
        }

        @objc private func viewportChanged() { scheduleViewportRefresh() }

        func scheduleViewportRefresh() {
            guard model.isImmersive, !refreshScheduled else { return }
            refreshScheduled = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                refreshScheduled = false
                guard model.isImmersive, documentID == model.documentID else { return }
                if let view = view as? ReaderPDFView { observeScroll(in: view) }
                model.immersiveViewport.refresh()
            }
        }

        func installDocument(in view: ReaderPDFView) {
            documentID = model.documentID
            installing = true
            view.document = model.document
            let position = model.readingPosition
            view.autoScales = position?.fitsWidth ?? true
            if let position, !position.fitsWidth { view.scaleFactor = position.scale }
            view.positionToRestore = position?.destination ?? view.documentStart
            view.needsLayout = true
            view.highlightedSelections = nil
            if let selection = position?.selection {
                view.setCurrentSelection(selection, animate: false)
            } else if model.isSample, model.selection?.text == ReaderModel.sampleSentence,
                      let sample = model.document?.findString(ReaderModel.sampleSentence, withOptions: []).first {
                sample.color = NSColor.selectedTextBackgroundColor.withAlphaComponent(0.65)
                view.highlightedSelections = [sample]
            }
            installing = false
            observeScroll(in: view)
            statusChanged()
            scheduleViewportRefresh()
        }

        @objc private func statusChanged() {
            guard !installing else { return }
            Task { @MainActor [weak self] in
                guard let self, let view, documentID == model.documentID else { return }
                if model.isImmersive { model.immersiveViewport.refresh() }
                model.zoom = view.scaleFactor
                if let page = view.currentPage, let document = view.document {
                    let index = document.index(for: page)
                    if (0..<document.pageCount).contains(index) { model.page = index }
                }
            }
        }

        @objc private func selectionChanged() {
            guard !installing, !model.isImmersive, let view, documentID == model.documentID else { return }
            if model.controls.isSelectionChangeSuppressed { return }
            let selection = view.currentSelection
            if model.controls.isShowingSearch, model.controls.shouldIgnoreSearchSelection(selection) { return }
            let index = selection?.pages.first.flatMap { view.document?.index(for: $0) } ?? model.page
            model.select(selection?.string, page: index)
        }

        func consumeSelectionChange() {
            selectionChanged()
        }
    }
}

final class ReaderPDFView: PDFView {
    var positionToRestore: PDFDestination?
    var viewportDidChange: (() -> Void)?
    weak var controls: PDFControls?
    private var wheelMonitor: Any?
    private var wheelDelta: CGFloat = 0

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        stopWheelMonitor()
        super.viewWillMove(toWindow: newWindow)
    }

    func stopWheelMonitor() {
        if let wheelMonitor { NSEvent.removeMonitor(wheelMonitor) }
        wheelMonitor = nil
        wheelDelta = 0
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, wheelMonitor == nil else { return }
        wheelMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            return self.handleWheel(event) ? nil : event
        }
    }

    private func handleWheel(_ event: NSEvent) -> Bool {
        guard !event.modifierFlags.intersection([.control, .command]).isEmpty,
              let window, event.window === window, let content = window.contentView,
              let hit = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil)
                  ?? event.locationInWindow),
              hit === self || hit.isDescendant(of: self),
              document != nil else { return false }
        guard event.momentumPhase.isEmpty else { return true }
        let delta = event.scrollingDeltaY
        guard delta != 0 else {
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) { wheelDelta = 0 }
            return false
        }
        zoomWheel(delta: delta, precise: event.hasPreciseScrollingDeltas,
                  reversed: event.isDirectionInvertedFromDevice,
                  at: convert(event.locationInWindow, from: nil))
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) { wheelDelta = 0 }
        return true
    }

    func finishZoomWheel() {
        wheelDelta = 0
    }

    func zoomWheel(delta: CGFloat, precise: Bool, reversed: Bool, at point: CGPoint) {
        guard let controls, let page = page(for: point, nearest: true) else { return }
        let normalized = (reversed ? -delta : delta) / (precise ? 100 : 1)
        if wheelDelta.sign != normalized.sign { wheelDelta = 0 }
        wheelDelta += normalized
        let steps = wheelDelta.rounded(.towardZero)
        guard steps != 0 else { return }
        wheelDelta -= steps
        let pagePoint = convert(point, to: page)
        controls.stepZoom(steps)
        layoutSubtreeIfNeeded()
        if let documentView, let scrollView = documentView.enclosingScrollView {
            let newPoint = documentView.convert(convert(pagePoint, from: page), from: self)
            let oldPoint = documentView.convert(point, from: self)
            let clip = scrollView.contentView
            var bounds = clip.bounds
            bounds.origin.x += newPoint.x - oldPoint.x
            bounds.origin.y += newPoint.y - oldPoint.y
            clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
            scrollView.reflectScrolledClipView(clip)
        }
    }

    var documentStart: PDFDestination? {
        guard let page = document?.page(at: 0) else { return nil }
        let bounds = page.bounds(for: displayBox)
        return PDFDestination(page: page, at: CGPoint(x: bounds.minX, y: bounds.maxY))
    }

    override func layout() {
        super.layout()
        viewportDidChange?()
        guard window != nil, let position = positionToRestore else { return }
        positionToRestore = nil
        go(to: position)
    }

}

struct PDFReadingPosition {
    let destination: PDFDestination?
    let scale: CGFloat
    let fitsWidth: Bool
    let selection: PDFSelection?

    @MainActor init(view: PDFView) {
        if let current = view.currentDestination, let page = current.page {
            destination = PDFDestination(page: page, at: current.point)
        } else {
            destination = nil
        }
        scale = view.scaleFactor
        fitsWidth = view.autoScales
        selection = view.currentSelection?.copy() as? PDFSelection
    }

    @MainActor init(saved: SavedPDFViewport, page: PDFPage, usePageStart: Bool) {
        let bounds = page.bounds(for: .cropBox)
        let point = usePageStart ? CGPoint(x: bounds.minX, y: bounds.maxY) : saved.point
        destination = PDFDestination(page: page, at: point)
        scale = min(PDFControls.maximumZoom, max(PDFControls.minimumZoom, saved.scale))
        fitsWidth = saved.fitsWidth
        selection = nil
    }
}

struct SavedPDFViewport: Codable {
    let pageIndex: Int
    let point: CGPoint
    let scale: CGFloat
    let fitsWidth: Bool

    @MainActor init?(position: PDFReadingPosition, document: PDFDocument) {
        guard let destination = position.destination, let page = destination.page else { return nil }
        let index = document.index(for: page)
        guard (0..<document.pageCount).contains(index), destination.point.x.isFinite,
              destination.point.y.isFinite, position.scale.isFinite, position.scale > 0 else { return nil }
        pageIndex = index
        point = destination.point
        scale = position.scale
        fitsWidth = position.fitsWidth
    }
}

@MainActor @Observable
final class PDFControls {
    static let minimumZoom: CGFloat = 0.15
    static let maximumZoom: CGFloat = 4
    weak var view: PDFView?
    @ObservationIgnored private(set) var searchQuery = ""
    @ObservationIgnored private(set) var searchMatches: [PDFSelection] = []
    @ObservationIgnored private(set) var searchMatchIndex: Int?
    var isShowingSearch = false
    @ObservationIgnored private var ignoredSearchSelection: PDFSelection?
    @ObservationIgnored private(set) var isSelectionChangeSuppressed = false
    var highlightedSelections: [PDFSelection]? {
        view?.highlightedSelections
    }
    var currentSearchSelection: PDFSelection? {
        searchMatchIndex.flatMap { searchMatches.indices.contains($0) ? searchMatches[$0] : nil }
    }
    var searchMatchCount: Int { searchMatches.count }
    var searchLabel: String {
        guard !searchQuery.isEmpty else { return "" }
        guard let index = searchMatchIndex else { return "无结果" }
        return "\(index + 1) / \(searchMatches.count)"
    }
    var searchResults: PDFSearchResults {
        PDFSearchResults(query: searchQuery, label: searchLabel, count: searchMatchCount, index: searchMatchIndex)
    }

    func presentSearch() {
        isShowingSearch = true
    }

    func search(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query != searchQuery else { return }
        searchQuery = query
        isShowingSearch = true
        guard let view, !query.isEmpty, let document = view.document else {
            searchMatches = []
            searchMatchIndex = nil
            view?.highlightedSelections = nil
            return
        }
        searchMatches = document.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
        searchMatchIndex = searchMatches.isEmpty ? nil : 0
        view.highlightedSelections = searchMatches.map { selection in
            let copy = selection.copy() as! PDFSelection
            copy.color = NSColor.systemBlue.withAlphaComponent(0.18)
            return copy
        }
        showCurrentSearchMatch()
    }

    func showNextSearchMatch() {
        guard !searchMatches.isEmpty, let index = searchMatchIndex else { return }
        searchMatchIndex = (index + 1) % searchMatches.count
        showCurrentSearchMatch()
    }

    func showPreviousSearchMatch() {
        guard !searchMatches.isEmpty, let index = searchMatchIndex else { return }
        searchMatchIndex = (index - 1 + searchMatches.count) % searchMatches.count
        showCurrentSearchMatch()
    }

    func dismissSearch() {
        searchQuery = ""
        searchMatches = []
        searchMatchIndex = nil
        isShowingSearch = false
        view?.highlightedSelections = nil
        if let view, view.currentSelection?.string == ignoredSearchSelection?.string {
            isSelectionChangeSuppressed = true
            view.clearSelection()
            isSelectionChangeSuppressed = false
        }
        ignoredSearchSelection = nil
    }

    func shouldIgnoreSearchSelection(_ selection: PDFSelection?) -> Bool {
        guard let ignoredSearchSelection, let selection else { return false }
        return ignoredSearchSelection.string == selection.string &&
            ignoredSearchSelection.pages.first === selection.pages.first
    }

    private func showCurrentSearchMatch() {
        guard let view, let selection = currentSearchSelection else { return }
        ignoredSearchSelection = selection
        let matchIndex = searchMatchIndex ?? 0
        view.highlightedSelections = searchMatches.enumerated().map { index, selection in
            let copy = selection.copy() as! PDFSelection
            copy.color = NSColor.systemBlue.withAlphaComponent(index == matchIndex ? 0.42 : 0.16)
            return copy
        }
        view.setCurrentSelection(selection, animate: false)
        view.scrollSelectionToVisible(nil)
    }

    func go(to entry: OutlineEntry) {
        guard let view, let destination = entry.destination, let page = destination.page else { return }
        view.clearSelection()
        view.go(to: page)
        let point = destination.point
        if point.x.isFinite, point.y.isFinite, page.bounds(for: view.displayBox).contains(point) {
            view.go(to: destination)
        }
    }

    func go(toPage index: Int) {
        guard let view, index >= 0, let page = view.document?.page(at: index) else { return }
        view.clearSelection()
        view.go(to: page)
    }

    func zoomIn() { stepZoom(1) }
    func zoomOut() { stepZoom(-1) }

    fileprivate func stepZoom(_ steps: CGFloat) {
        if let view { setZoom(view.scaleFactor * pow(1.2, steps)) }
    }

    func setZoom(_ scale: CGFloat) {
        guard let view, view.document != nil, scale.isFinite else { return }
        view.autoScales = false
        view.minScaleFactor = Self.minimumZoom
        view.maxScaleFactor = Self.maximumZoom
        view.scaleFactor = min(Self.maximumZoom, max(Self.minimumZoom, scale))
    }

    func fit() {
        guard let view, view.document != nil else { return }
        view.autoScales = true
    }
}

struct PDFSearchResults: Equatable {
    let query: String
    let label: String
    let count: Int
    let index: Int?
    static let empty = Self(query: "", label: "", count: 0, index: nil)

    func isCurrent(for expectedQuery: String) -> Bool {
        query == expectedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
