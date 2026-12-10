import AppKit
import PDFKit

struct CustomOutlineChapter: Codable, Identifiable {
    var id = UUID()
    var title: String
    var pageIndex: Int
    var point: CGPoint? = nil

    func entry(in document: PDFDocument) -> OutlineEntry? {
        guard (0..<document.pageCount).contains(pageIndex), let page = document.page(at: pageIndex) else { return nil }
        let bounds = page.bounds(for: .cropBox)
        let target = point ?? CGPoint(x: bounds.minX, y: bounds.maxY)
        return OutlineEntry(id: id.uuidString, title: title, page: pageIndex,
                            destination: PDFDestination(page: page, at: target), children: [])
    }
}

@MainActor
enum ChapterDetector {
    private struct Line {
        let text: String
        let bounds: CGRect
        let size: CGFloat
        let isBold: Bool
    }

    private struct Candidate {
        let chapter: CustomOutlineChapter
        let style: Style
        let size: CGFloat
        let edgeText: String?
        let isIsolatedBold: Bool
        let localBodySize: CGFloat?
    }

    private enum Style {
        case chapter, numbered, title
    }

    private static let chapterPrefix = #"(?:(?:chapter|section|part|book|appendix)\s+(?:\d+|[ivxlcdm]+|[a-z])(?=$|[\s.:、\-–—])|第\s*[\d〇零一二三四五六七八九十百千两兩]+\s*[章节節篇部卷回]|附[录錄](?:\s|[A-Z\d:]|$))"#
    private static let numberPrefix = #"(?:\d{1,3}(?:\.\d{1,3})+\.?\s*|\d{1,3}[.、)]\s*|[ivxlcdm]+[.)]\s+|[一二三四五六七八九十]+、\s*)"#
    private static let chapterLabel = regex("^" + chapterPrefix)
    private static let numberedLabel = regex("^" + numberPrefix + #"\p{L}"#)
    private static let standaloneLabel = regex("^(?:" + chapterPrefix + #"|\d{1,3}(?:\.\d{1,3})+|\d{1,3}[.)、])[\s.:、\-–—]*$"#)
    private static let captionLabel = regex(#"^(?:(?:fig(?:ure)?\.?|table|chart)\s+|[图圖表]\s*)\d"#)
    private static let contentsTitle = regex(#"^(?:table of contents|contents|目\s*[录錄])$"#)
    private static let contentsLeader = regex(#"(?:[.·…．]\s*){2,}[\divxlcdm]+$"#)
    private static let commonTitles: Set<String> = [
        "abstract", "introduction", "preface", "conclusion", "conclusions", "references", "bibliography",
        "摘要", "引言", "绪论", "前言", "结论", "参考文献", "致谢"
    ]

    static func detect(in document: PDFDocument) async -> [CustomOutlineChapter] {
        var candidates: [Candidate] = []
        var bodySizes: [Int: Int] = [:]
        var edgePages: [String: Set<Int>] = [:]
        let clock = ContinuousClock()
        var lastYield = clock.now
        for pageIndex in 0..<document.pageCount {
            guard !Task.isCancelled else { return [] }
            if let page = document.page(at: pageIndex) {
                autoreleasepool {
                    inspect(page, index: pageIndex, candidates: &candidates, bodySizes: &bodySizes, edgePages: &edgePages)
                }
            }
            // Keep PDFKit on the reader's actor and let the window process events between page reads.
            if lastYield.duration(to: clock.now) >= .milliseconds(12) {
                await Task.yield()
                lastYield = clock.now
            }
        }

        let documentBodySize = dominantSize(in: bodySizes)

        return candidates.compactMap { candidate in
            if let edgeText = candidate.edgeText, (edgePages[edgeText]?.count ?? 0) > 1 { return nil }
            let bodySize = candidate.localBodySize ?? documentBodySize
            switch candidate.style {
            case .chapter:
                return candidate.chapter
            case .numbered:
                if let bodySize, candidate.size < bodySize { return nil }
                return candidate.chapter
            case .title:
                if let bodySize, candidate.size >= max(bodySize + 2, bodySize * 1.16) { return candidate.chapter }
                return candidate.isIsolatedBold ? candidate.chapter : nil
            }
        }
    }

    private static func inspect(_ page: PDFPage, index: Int, candidates: inout [Candidate],
                                bodySizes: inout [Int: Int], edgePages: inout [String: Set<Int>]) {
        let length = page.numberOfCharacters
        guard length > 0, let selection = page.selection(for: NSRange(location: 0, length: length)) else { return }
        let bounds = page.bounds(for: .cropBox)
        let selections = selection.selectionsByLine()
        let hasContentsTitle = selections.prefix(6).contains { line in
            line.string.map { matches(contentsTitle, text: normalized($0)) } ?? false
        }
        if hasContentsTitle { return }

        let originalLines = selections.compactMap { line(from: $0, on: page, in: bounds) }
        let gutter = columnGutter(in: originalLines, pageBounds: bounds)
        let lines = originalLines.flatMap { line in
            guard let gutter else { return [line] }
            return fragments(of: line, on: page, at: gutter, in: bounds)
        }
        var pageSizes: [Int: Int] = [:]
        var regularBodyLineCount = 0
        for line in lines {
            if isAtEdge(line, in: bounds) {
                edgePages[line.text.lowercased(), default: []].insert(index)
                continue
            }
            let style = style(of: line.text)
            if line.text.count >= 6, style != .chapter, style != .numbered, !matches(standaloneLabel, text: line.text) {
                // Weight font sizes by text volume so short lines and CJK prose still count.
                let size = Int((line.size * 2).rounded())
                bodySizes[size, default: 0] += line.text.count
                if !line.isBold {
                    pageSizes[size, default: 0] += line.text.count
                    regularBodyLineCount += 1
                }
            }
        }

        let localBodySize = regularBodyLineCount >= 2 ? dominantSize(in: pageSizes) : nil
        for group in readingGroups(lines, gutter: gutter) {
            var cursor = 0
            while cursor < group.count {
                let first = group[cursor]
                let initialStyle = style(of: first.text)
                let isLabel = matches(standaloneLabel, text: first.text)
                guard initialStyle != nil || isLabel else { cursor += 1; continue }
                let previous = cursor > 0 ? group[cursor - 1] : nil
                var title = first.text
                var last = first
                var lineCount = 1
                while cursor + 1 < group.count, lineCount < 3 {
                    let next = group[cursor + 1]
                    guard joinsHeading(next, after: last, startingWith: first, title: title, bodySize: localBodySize) else { break }
                    title += " " + next.text
                    last = next
                    cursor += 1
                    lineCount += 1
                }
                cursor += 1
                guard let headingStyle = style(of: title) else { continue }
                let next = cursor < group.count ? group[cursor] : nil
                let isolated = regularBodyLineCount >= 2 && (previous != nil || next != nil) && first.isBold &&
                    hasGap(between: previous, and: first) && hasGap(between: last, and: next)
                let x = gutter.map { first.bounds.minX >= $0 ? max($0, first.bounds.minX - 12) : bounds.minX } ?? bounds.minX
                let y = min(bounds.maxY - 1, first.bounds.maxY + 12)
                let point = CGPoint(x: x, y: y)
                let edgeText = isAtEdge(first, in: bounds) ? first.text.lowercased() : nil
                candidates.append(Candidate(chapter: CustomOutlineChapter(title: title, pageIndex: index, point: point),
                                            style: headingStyle, size: first.size, edgeText: edgeText,
                                            isIsolatedBold: isolated, localBodySize: localBodySize))
            }
        }
    }

    private static func style(of text: String) -> Style? {
        guard (2...110).contains(text.count), text.contains(where: \.isLetter),
              let last = text.last, !".。!?！？;；,，".contains(last),
              !matches(contentsLeader, text: text), !matches(captionLabel, text: text) else { return nil }
        if commonTitles.contains(text.lowercased()) || matches(chapterLabel, text: text) { return .chapter }
        guard text.split(separator: " ").count <= 16 else { return nil }
        if matches(numberedLabel, text: text) { return .numbered }
        return .title
    }

    private static func fragments(of original: Line, on page: PDFPage, at gutter: CGFloat, in bounds: CGRect) -> [Line] {
        let lineBounds = original.bounds
        let halfGap = min(11, original.size * 0.65)
        guard lineBounds.minX < gutter - halfGap, lineBounds.maxX > gutter + halfGap else { return [original] }

        // Use spatial selections because PDFKit's character offsets can disagree with a merged line's string.
        let left = CGRect(x: lineBounds.minX, y: lineBounds.minY, width: gutter - halfGap - lineBounds.minX, height: lineBounds.height)
        let right = CGRect(x: gutter + halfGap, y: lineBounds.minY, width: lineBounds.maxX - gutter - halfGap, height: lineBounds.height)
        let fragments = [left, right].compactMap { rect in
            page.selection(for: rect).flatMap { line(from: $0, on: page, in: bounds) }
        }
        guard fragments.count == 2, fragments[0].text + " " + fragments[1].text == original.text,
              fragments[0].bounds.minX < gutter, fragments[1].bounds.minX >= gutter else { return [original] }
        // The left selection may include the synthetic space spanning the gutter.
        return zip(fragments, [left, right]).map { fragment, rect in
            Line(text: fragment.text, bounds: fragment.bounds.intersection(rect), size: fragment.size, isBold: fragment.isBold)
        }
    }

    private static func line(from selection: PDFSelection, on page: PDFPage, in bounds: CGRect) -> Line? {
        let text = normalized(selection.string ?? "")
        let lineBounds = selection.bounds(for: page)
        guard !text.isEmpty, bounds.intersects(lineBounds) else { return nil }
        let attributed = selection.attributedString
        let font = attributed.flatMap { $0.length > 0 ? $0.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil }
        let size = font?.pointSize ?? lineBounds.height
        guard (0.5...500).contains(size) else { return nil }
        let isBold = font?.fontDescriptor.symbolicTraits.contains(.bold) == true
        return Line(text: text, bounds: lineBounds, size: size, isBold: isBold)
    }

    private static func columnGutter(in lines: [Line], pageBounds bounds: CGRect) -> CGFloat? {
        let body = lines.filter { $0.text.count >= 6 && !isAtEdge($0, in: bounds) }
        let ordered = body.sorted { $0.bounds.midY > $1.bounds.midY }
        let split = stride(from: 0.36, through: 0.65, by: 0.02).compactMap { fraction -> (x: CGFloat, support: Int)? in
            let x = bounds.minX + bounds.width * fraction
            let left = ordered.filter { $0.bounds.maxX <= x }
            let right = ordered.filter { $0.bounds.minX >= x }
            let support = min(left.count, right.count)
            guard support >= 3, (left.count + right.count) * 4 >= body.count * 3,
                  let leftTop = left.first, let leftBottom = left.last,
                  let rightTop = right.first, let rightBottom = right.last,
                  min(leftTop.bounds.midY, rightTop.bounds.midY) - max(leftBottom.bounds.midY, rightBottom.bounds.midY) >= 24,
                  let leftEdge = left.map(\.bounds.maxX).max(), let rightEdge = right.map(\.bounds.minX).min(), rightEdge - leftEdge >= 20
            else { return nil }
            return ((leftEdge + rightEdge) / 2, support)
        }.max { $0.support < $1.support }
        return split?.x
    }

    private static func readingGroups(_ lines: [Line], gutter: CGFloat?) -> [[Line]] {
        let ordered = lines.sorted {
            if $0.bounds.midY == $1.bounds.midY { return $0.bounds.minX < $1.bounds.minX }
            return $0.bounds.midY > $1.bounds.midY
        }
        guard let gutter else { return [ordered] }

        var groups: [[Line]] = []
        var left: [Line] = []
        var right: [Line] = []
        for line in ordered {
            if line.bounds.maxX <= gutter { left.append(line) }
            else if line.bounds.minX >= gutter { right.append(line) }
            else {
                groups.append(contentsOf: [left, right, [line]].filter { !$0.isEmpty })
                left.removeAll(keepingCapacity: true)
                right.removeAll(keepingCapacity: true)
            }
        }
        groups.append(contentsOf: [left, right].filter { !$0.isEmpty })
        return groups
    }

    private static func joinsHeading(_ next: Line, after last: Line, startingWith first: Line,
                                     title: String, bodySize: CGFloat?) -> Bool {
        let followsLabel = matches(standaloneLabel, text: last.text)
        guard (followsLabel || !isSentenceEnding(last.text)), style(of: next.text) == .title,
              title.count + next.text.count < 110,
              abs(next.size - first.size) <= 0.6, first.isBold == next.isBold,
              first.isBold || followsLabel || bodySize.map({ first.size >= $0 * 1.16 }) == true,
              abs(next.bounds.minX - first.bounds.minX) <= first.size * 0.65 ||
                abs(next.bounds.midX - first.bounds.midX) <= first.size * 0.65 else { return false }
        let gap = last.bounds.midY - next.bounds.midY
        let maxSpacing: CGFloat = followsLabel ? 1.7 : 1.5
        return gap >= first.size * 0.7 && gap <= first.size * maxSpacing
    }

    private static func isSentenceEnding(_ text: String) -> Bool {
        text.last.map { ".。!?！？;；".contains($0) } ?? false
    }

    private static func hasGap(between upper: Line?, and lower: Line?) -> Bool {
        guard let upper, let lower else { return true }
        return upper.bounds.midY - lower.bounds.midY >= max(upper.size, lower.size) * 1.65
    }

    private static func isAtEdge(_ line: Line, in bounds: CGRect) -> Bool {
        line.bounds.midY >= bounds.maxY - bounds.height * 0.09 || line.bounds.midY <= bounds.minY + bounds.height * 0.09
    }

    private static func dominantSize(in sizes: [Int: Int]) -> CGFloat? {
        sizes.max { lhs, rhs in
            lhs.value == rhs.value ? lhs.key > rhs.key : lhs.value < rhs.value
        }.map { CGFloat($0.key) / 2 }
    }

    private static func normalized(_ text: String) -> String {
        let normalizedWidth = text.folding(options: .widthInsensitive, locale: nil)
        return normalizedWidth.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }

    private static func matches(_ expression: NSRegularExpression, text: String) -> Bool {
        expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
