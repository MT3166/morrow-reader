import AppKit
import Observation
import PDFKit
import SwiftUI

struct ImmersivePageFrame: Equatable {
    let index: Int
    let frame: CGRect
    let progress: CGFloat
}

@MainActor @Observable
final class ImmersiveViewport {
    private(set) var pages: [ImmersivePageFrame] = []
    @ObservationIgnored private weak var view: ReaderPDFView?

    init() {}

    func preservePosition() {
        guard let view, let destination = view.currentDestination, let page = destination.page else { return }
        view.positionToRestore = PDFDestination(page: page, at: destination.point)
        view.needsLayout = true
    }

    func connect(_ view: ReaderPDFView) {
        self.view = view
    }

    func disconnect(_ view: ReaderPDFView) {
        guard self.view === view else { return }
        self.view = nil
        pages = []
    }

    func refresh() {
        guard let view, let document = view.document else {
            pages = []
            return
        }
        let visible = view.bounds
        let frames = view.visiblePages.compactMap { page -> ImmersivePageFrame? in
            let index = document.index(for: page)
            guard (0..<document.pageCount).contains(index) else { return nil }
            let rect = view.convert(page.bounds(for: view.displayBox), from: page)
            guard rect.width > 0, rect.height > 0, rect.intersects(visible) else { return nil }
            let top = view.isFlipped ? rect.minY - visible.minY : visible.maxY - rect.maxY
            let frame = CGRect(x: rect.minX - visible.minX, y: top, width: rect.width, height: rect.height)
            let start = index == 0 ? 0 : visible.height / 2
            let end = index == document.pageCount - 1 ? visible.height - rect.height : visible.height / 2 - rect.height
            let progress = min(1, max(0, (start - top) / max(1, start - end)))
            return ImmersivePageFrame(index: index, frame: frame, progress: progress)
        }.sorted { $0.index < $1.index }
        if pages != frames { pages = frames }
    }

    fileprivate func forwardWheel(_ event: NSEvent, from input: NSView) {
        guard let view else { return }
        if !event.modifierFlags.intersection([.control, .command]).isEmpty {
            guard event.momentumPhase.isEmpty else { return }
            let point = input.convert(event.locationInWindow, from: nil)
            let width = max(input.bounds.width, 1)
            let height = max(input.bounds.height, 1)
            let vertical = input.isFlipped == view.isFlipped ? point.y / height : 1 - point.y / height
            let target = CGPoint(x: view.bounds.minX + point.x / width * view.bounds.width,
                                 y: view.bounds.minY + vertical * view.bounds.height)
            view.zoomWheel(delta: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas,
                           reversed: event.isDirectionInvertedFromDevice, at: target)
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) { view.finishZoomWheel() }
        } else {
            view.documentView?.enclosingScrollView?.scrollWheel(with: event)
        }
    }

    fileprivate func scroll(by distance: CGFloat) {
        guard let scroll = view?.documentView?.enclosingScrollView else { return }
        let clip = scroll.contentView
        var bounds = clip.bounds
        bounds.origin.y += scroll.documentView?.isFlipped == true ? distance : -distance
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scroll.reflectScrolledClipView(clip)
    }

    fileprivate var pageStep: CGFloat {
        (view?.bounds.height ?? 0) * 0.9
    }

    fileprivate func containsResponder(_ responder: NSResponder?) -> Bool {
        guard let view, let responder = responder as? NSView else { return false }
        return responder === view || responder.isDescendant(of: view)
    }
}

struct ImmersiveInput: NSViewRepresentable {
    let viewport: ImmersiveViewport

    func makeNSView(context: Context) -> ImmersiveInputView {
        let view = ImmersiveInputView()
        view.viewport = viewport
        return view
    }

    func updateNSView(_ view: ImmersiveInputView, context: Context) {
        view.viewport = viewport
    }

    static func dismantleNSView(_ view: ImmersiveInputView, coordinator: ()) {
        view.stopMonitoring()
    }
}

@MainActor
final class ImmersiveInputView: NSView {
    weak var viewport: ImmersiveViewport?
    private var monitor: Any?
    private var rightPaneActive = false
    private var forwardingGesture = false
    private var pendingMomentum = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopMonitoring()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown, .leftMouseDown]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
    }

    func stopMonitoring() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        rightPaneActive = false
        forwardingGesture = false
        pendingMomentum = false
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let window, event.window === window, let viewport else { return event }
        let point = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(point)
        if event.type == .leftMouseDown {
            rightPaneActive = inside && !isControl(at: event.locationInWindow, in: window)
            return event
        }
        if event.type == .scrollWheel {
            if event.phase.contains(.began) || (event.phase.isEmpty && event.momentumPhase.isEmpty) {
                pendingMomentum = false
                forwardingGesture = inside && !isControl(at: event.locationInWindow, in: window)
            } else if event.momentumPhase.contains(.began) {
                forwardingGesture = pendingMomentum
                pendingMomentum = false
            }
            let shouldForward = forwardingGesture || (inside && !isControl(at: event.locationInWindow, in: window))
            guard shouldForward else { return event }
            viewport.forwardWheel(event, from: self)
            if event.phase.contains(.ended) {
                pendingMomentum = forwardingGesture
                forwardingGesture = false
            } else if event.phase.contains(.cancelled) || event.momentumPhase.contains(.ended) ||
                event.momentumPhase.contains(.cancelled) || (event.phase.isEmpty && event.momentumPhase.isEmpty) {
                forwardingGesture = false
                pendingMomentum = false
            }
            return nil
        }
        guard event.type == .keyDown,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              !(window.firstResponder is NSTextView),
              !(window.firstResponder is NSControl) else { return event }
        let distance: CGFloat
        switch event.keyCode {
        case 116: distance = -viewport.pageStep
        case 121: distance = viewport.pageStep
        case 126: distance = -40
        case 125: distance = 40
        case 49:
            guard rightPaneActive || viewport.containsResponder(window.firstResponder) else { return event }
            distance = event.modifierFlags.contains(.shift) ? -viewport.pageStep : viewport.pageStep
        default: return event
        }
        viewport.scroll(by: distance)
        return nil
    }

    private func isControl(at point: NSPoint, in window: NSWindow) -> Bool {
        guard let content = window.contentView else { return false }
        var hit = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
        while let current = hit {
            if current is NSControl || current is NSTextView || current is NSScrollView { return true }
            hit = current.superview
        }
        return false
    }
}
