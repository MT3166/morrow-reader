import AppKit
import PDFKit
import SwiftUI

struct ImmersiveBlock: Identifiable, Equatable {
    let id: Int
    let text: String
    let bounds: CGRect?
    var translation: String? = nil
    var partial: String? = nil
    var error: String? = nil
    var lineBounds: [CGRect] = []

    var visibleTranslation: String? { translation ?? partial }
    var readingText: String {
        let content = visibleTranslation ?? text
        if let error { return error + "\n" + content }
        return content
    }
}

@MainActor
enum ImmersiveText {
    static func blocks(page: PDFPage, limit: Int) -> [ImmersiveBlock] {
        guard limit > 0, let text = page.string, !text.isEmpty else { return [] }
        let source = text as NSString
        var result: [ImmersiveBlock] = []

        func appendChunk(_ range: NSRange) {
            let raw = source.substring(with: range)
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let selection = page.selection(for: range)
            let rect = selection?.bounds(for: page).standardized
            let bounds = rect.flatMap { $0.isEmpty || $0.isNull ? nil : $0 }
            let lines = selection?.selectionsByLine().map { $0.bounds(for: page).standardized }
                .filter { !$0.isEmpty && !$0.isNull } ?? []
            result.append(ImmersiveBlock(id: result.count, text: trimmed, bounds: bounds, lineBounds: lines))
        }

        func appendParagraph(_ range: NSRange) {
            guard range.length > 0 else { return }
            let paragraph = source.substring(with: range)
            var chunkStart = range.location
            var chunkLength = 0
            for character in paragraph {
                let length = String(character).utf16.count
                if chunkLength > 0 && chunkLength + length > limit {
                    appendChunk(NSRange(location: chunkStart, length: chunkLength))
                    chunkStart += chunkLength
                    chunkLength = 0
                }
                chunkLength += length
            }
            if chunkLength > 0 { appendChunk(NSRange(location: chunkStart, length: chunkLength)) }
        }

        var paragraph: NSRange?
        var previous: CGRect?
        var cursor = 0
        while cursor < source.length {
            let line = source.lineRange(for: NSRange(location: cursor, length: 0))
            cursor = NSMaxRange(line)
            let content = source.substring(with: line).trimmingCharacters(in: .newlines)
            let range = NSRange(location: line.location, length: content.utf16.count)
            let blank = content.trimmingCharacters(in: .whitespaces).isEmpty
            let box = blank ? nil : page.selection(for: range)?.bounds(for: page).standardized
            if let last = previous, let box, let group = paragraph,
               box.midY < last.midY, last.minY - box.maxY < max(last.height, box.height) * 0.65,
               abs(last.minX - box.minX) < max(last.height, box.height) * 2,
               abs(last.height - box.height) < last.height * 0.3 {
                paragraph = NSUnionRange(group, range)
            } else {
                if let paragraph { appendParagraph(paragraph) }
                paragraph = blank ? nil : range
            }
            previous = box
        }
        if let paragraph { appendParagraph(paragraph) }
        return result
    }
}

struct ImmersiveSheet: NSViewRepresentable {
    let page: PDFPage
    let blocks: [ImmersiveBlock]
    let reflow: Bool
    let progress: CGFloat

    func makeNSView(context: Context) -> ImmersiveSheetView { ImmersiveSheetView() }

    func updateNSView(_ view: ImmersiveSheetView, context: Context) {
        view.update(page: page, blocks: blocks, reflow: reflow, progress: progress)
    }
}

@MainActor
final class ImmersiveSheetView: NSView {
    private var page: PDFPage?
    private var blocks: [ImmersiveBlock] = []
    private var reflow = false
    private var progress: CGFloat = 0
    private var sample: NSBitmapImageRep?
    private var sampledPage = false
    private var safeLines: [Int: Bool] = [:]

    func update(page: PDFPage, blocks: [ImmersiveBlock], reflow: Bool, progress: CGFloat) {
        let pageChanged = self.page !== page
        let blocksChanged = self.blocks != blocks
        let modeChanged = self.reflow != reflow
        let progressChanged = self.progress != progress
        if pageChanged {
            sample = nil
            sampledPage = false
        }
        if pageChanged || self.blocks.map(\.id) != blocks.map(\.id) ||
            self.blocks.map(\.lineBounds) != blocks.map(\.lineBounds) { safeLines.removeAll() }
        self.page = page
        self.blocks = blocks
        self.reflow = reflow
        self.progress = progress
        if pageChanged || blocksChanged || modeChanged || (reflow && progressChanged) { needsDisplay = true }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let page, let context = NSGraphicsContext.current?.cgContext else { return }
        let box = page.bounds(for: .cropBox).standardized
        guard box.width > 0, box.height > 0, bounds.width > 0, bounds.height > 0 else { return }
        context.saveGState()
        context.scaleBy(x: bounds.width / box.width, y: bounds.height / box.height)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.clip(to: box)
        if reflow {
            drawReflow(in: box, context: context)
        } else {
            context.setFillColor(NSColor.white.cgColor)
            context.fill(box)
            page.draw(with: .cropBox, to: context)
            drawTranslations(in: box, context: context)
        }
        context.restoreGState()
    }

    private func drawTranslations(in box: CGRect, context: CGContext) {
        var omitted = false
        guard blocks.contains(where: { $0.visibleTranslation != nil }) else { return }
        if !sampledPage, let page {
            if page.rotation % 360 == 0 && box.origin == .zero {
                sample = backgroundSample(page: page, box: box)
            }
            sampledPage = true
        }
        for block in blocks {
            guard let translation = block.visibleTranslation?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !translation.isEmpty else { continue }
            guard let rect = block.bounds, !rect.isEmpty, box.contains(rect), !block.lineBounds.isEmpty,
                  let bitmap = sample, let fitted = fittedText(translation, in: rect) else {
                omitted = true
                continue
            }
            let safe = safeLines[block.id] ?? block.lineBounds.allSatisfy { hasWhiteBorder($0, in: bitmap, box: box) }
            safeLines[block.id] = safe
            guard safe else { omitted = true; continue }
            context.setFillColor(NSColor.white.cgColor)
            for line in block.lineBounds { context.fill(line.intersection(box)) }
            fitted.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
        if omitted {
            let label = NSAttributedString(string: "部分译文需切换到文字重排", attributes: [
                .font: NSFont.systemFont(ofSize: 10),
                .foregroundColor: NSColor.secondaryLabelColor,
                .backgroundColor: NSColor.windowBackgroundColor
            ])
            label.draw(at: CGPoint(x: box.minX + 8, y: box.minY + 8))
        }
    }

    private func backgroundSample(page: PDFPage, box: CGRect) -> NSBitmapImageRep? {
        guard box.width <= 4096, box.height <= 4096 else { return nil }
        let width = Int(ceil(box.width))
        let height = Int(ceil(box.height))
        guard width > 0, height > 0,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                           isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        let context = graphics.cgContext
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        context.translateBy(x: -box.minX, y: -box.minY)
        page.draw(with: .cropBox, to: context)
        return bitmap
    }

    private func hasWhiteBorder(_ rect: CGRect, in bitmap: NSBitmapImageRep, box: CGRect) -> Bool {
        guard box.contains(rect), !rect.isEmpty else { return false }
        let x0 = Int(floor(rect.minX - box.minX)) - 2
        let x1 = Int(ceil(rect.maxX - box.minX)) + 2
        let y0 = Int(floor(rect.minY - box.minY)) - 2
        let y1 = Int(ceil(rect.maxY - box.minY)) + 2
        guard x0 >= 0, y0 >= 0, x1 < bitmap.pixelsWide, y1 < bitmap.pixelsHigh else { return false }
        func white(_ x: Int, _ y: Int) -> Bool {
            guard let color = bitmap.colorAt(x: x, y: bitmap.pixelsHigh - 1 - y)?.usingColorSpace(.deviceRGB) else { return false }
            return color.redComponent > 0.97 && color.greenComponent > 0.97 && color.blueComponent > 0.97
        }
        for x in x0...x1 where !white(x, y0) || !white(x, y1) { return false }
        for y in y0...y1 where !white(x0, y) || !white(x1, y) { return false }
        return true
    }

    private func fittedText(_ text: String, in rect: CGRect) -> NSAttributedString? {
        let baseSize = min(18, max(6, rect.height / max(1, CGFloat(text.filter { $0 == "\n" }.count + 1))))
        var size = baseSize
        while size >= max(6, baseSize * 0.72) {
            let value = NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: size),
                .foregroundColor: NSColor.black
            ])
            let measured = value.boundingRect(with: CGSize(width: rect.width, height: .greatestFiniteMagnitude),
                                              options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            if measured.width <= rect.width + 0.1 && measured.height <= rect.height + 0.1 { return value }
            size -= 0.5
        }
        return nil
    }

    private func drawReflow(in box: CGRect, context: CGContext) {
        context.setFillColor(NSColor.textBackgroundColor.cgColor)
        context.fill(box)
        let margin: CGFloat = min(32, box.width * 0.08)
        let width = max(1, box.width - margin * 2)
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = 12
        style.lineSpacing = 4
        let content = blocks.map(\.readingText).joined(separator: "\n\n")
        let value = NSAttributedString(string: content, attributes: [
            .font: NSFont.systemFont(ofSize: 14),
            .foregroundColor: NSColor.textColor,
            .paragraphStyle: style
        ])
        let height = ceil(value.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                             options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
        let available = max(0, box.height - margin * 2)
        let fraction = progress.isFinite ? min(1, max(0, progress)) : 0
        let offset = max(0, height - available) * fraction
        let textRect = CGRect(x: box.minX + margin, y: box.maxY - margin - height + offset,
                              width: width, height: height)
        value.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
    }
}
