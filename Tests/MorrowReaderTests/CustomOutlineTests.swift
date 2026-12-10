import AppKit
import CoreText
import PDFKit
import Testing
@testable import MorrowReader

@MainActor
struct CustomOutlineTests {
    @Test func detectsChapterNumbersAndLargeTitlesWithoutIncludingContentsOrRunningHeaders() async throws {
        let body = "This paragraph contains the details that belong in the main body of the document."
        let model = ReaderModel()
        model.open(data: try makePDF([
            [("Contents", 26, 716), ("Chapter 1 Setup ........ 2", 12, 680), ("Chapter 2 Results ........ 3", 12, 660)],
            [("Research notes", 18, 762), ("Chapter 1 Setup", 12, 680), (body, 12, 645), (body, 12, 625)],
            [("Research notes", 18, 762), ("Results and Discussion", 24, 650), (body, 12, 615), (body, 12, 595)],
            [("Research notes", 18, 762), ("2.1 Detailed calculations", 18, 540), (body, 12, 505)],
            [("Research notes", 18, 762), ("第三章 总结", 12, 700), (body, 12, 670)],
        ]), title: "Untitled.pdf")

        #expect(model.canCustomizeOutline)
        #expect(await model.generateCustomOutline()?.value == true)
        #expect(model.outline.map(\.title) == ["Chapter 1 Setup", "Results and Discussion", "2.1 Detailed calculations", "第三章 总结"])
        #expect(model.outline.map(\.page) == [1, 2, 3, 4])
        let result = try #require(model.outline.first { $0.page == 2 })
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 520, height: 460))
        view.document = model.document
        model.controls.view = view
        model.controls.go(to: result)
        #expect(view.currentPage === model.document?.page(at: 2))
        let destination = try #require(result.destination)
        #expect(abs(destination.point.y - 650) < 35)
    }

    @Test func leavesExistingOutlineInPlaceAndAllowsManualChaptersForPagesWithoutText() async throws {
        let model = ReaderModel()
        model.openSample()
        #expect(!model.canCustomizeOutline)
        #expect(model.generateCustomOutline() == nil)
        model.saveCustomChapter(title: "No replacement", pageIndex: 0)
        #expect(model.outline.first?.title == "The Art of Noticing")

        model.open(data: try makePDF([[], []]), title: "Scanned.pdf")
        #expect(model.canCustomizeOutline)
        #expect(await model.generateCustomOutline()?.value == false)
        model.saveCustomChapter(title: " ", pageIndex: 0)
        model.saveCustomChapter(title: "Invalid page", pageIndex: 2)
        #expect(model.outline.isEmpty)
        model.saveCustomChapter(title: "  A manual chapter  ", pageIndex: 1)
        #expect(model.outline.map(\.title) == ["A manual chapter"])
        #expect(model.outline.first?.page == 1)
        #expect(model.generateCustomOutline() == nil)
    }

    @Test func recognizesHeadingsInShortLineLayoutsAndSkipsNumberedProse() async throws {
        let model = ReaderModel()
        model.open(data: try makePDF([
            [("阅读的方法", 26, 695), ("沿着一行一行的文字慢慢阅读", 12, 650), ("第一个例子说明了这种方法", 12, 625)],
            [("Materials and Methods", 24, 690), ("Chapter 1 described the previous study.", 12, 650),
             ("2 samples were excluded", 12, 625), ("Only the control group was kept", 12, 600)],
            [("3 Findings", 23, 695), ("The results are presented below", 12, 650)],
        ]), title: "Short lines.pdf")

        #expect(await model.generateCustomOutline()?.value == true)
        #expect(model.outline.map(\.title) == ["阅读的方法", "Materials and Methods", "3 Findings"])
    }

    @Test func joinsSplitAndWrappedHeadingsAndNormalizesFullWidthNumbering() async throws {
        let model = ReaderModel()
        let body = "This is a line of regular text followed by some more details."
        model.open(data: try makeLayoutPDF([
            [Line("Chapter II", 18, 700, bold: true), Line("Building the Reading", 18, 674, bold: true),
             Line("Environment", 18, 649, bold: true), Line(body, 12, 606), Line(body, 12, 591)],
            [Line("２．１　复杂版式", 12, 700, bold: true), Line(body, 12, 670), Line(body, 12, 655)],
            [Line("2.2", 14, 700), Line("Reading in context", 14, 678), Line(body, 12, 645), Line(body, 12, 630)],
            [Line("Chapter 3 Close Reading", 12, 700), Line("We begin by looking at the first example", 12, 683),
             Line(body, 12, 668), Line(body, 12, 653)],
        ]), title: "Wrapped.pdf")

        #expect(await model.generateCustomOutline()?.value == true)
        #expect(model.outline.map(\.title) == ["Chapter II Building the Reading Environment", "2.1 复杂版式",
                                               "2.2 Reading in context", "Chapter 3 Close Reading"])
        #expect(model.outline.map(\.page) == [0, 1, 2, 3])
        let point = try #require(model.outline.first?.destination?.point)
        #expect(point.y > 700)
    }

    @Test func readsTwoColumnsInOrderAndRecognizesSameSizeBoldHeadings() async throws {
        let left = "The notes and relevant details are set out below."
        let right = "There is a second column with a different subject."
        let model = ReaderModel()
        model.open(data: try makeLayoutPDF([[
            Line("1 Methods", 11, 704, bold: true), Line("3 Interpretation", 11, 704, x: 322, bold: true),
            Line(left, 11, 675), Line(right, 11, 675, x: 322),
            Line("Important detail", 11, 660, bold: true), Line(right, 11, 660, x: 322),
            Line(left, 11, 645), Line(right, 11, 645, x: 322),
            Line("Sources and Materials", 11, 602, bold: true), Line("4 Implications", 11, 602, x: 322, bold: true),
            Line(left, 11, 574), Line(right, 11, 574, x: 322),
            Line("Figure 2. Equipment", 11, 529, bold: true), Line(right, 11, 529, x: 322),
            Line(left, 11, 500), Line(right, 11, 500, x: 322),
        ]]), title: "Two columns.pdf")

        #expect(await model.generateCustomOutline()?.value == true)
        #expect(model.outline.map(\.title) == ["1 Methods", "Sources and Materials", "3 Interpretation", "4 Implications"])
        let last = try #require(model.outline.last?.destination?.point)
        #expect(last.x > 300)
    }

    @Test func comparesTypographyWithTheCurrentPagesBodyText() async throws {
        let dense = "The findings concern an independent series of observations at this location."
        let model = ReaderModel()
        model.open(data: try makePDF([
            [("Research Notes", 20, 704), (dense, 10, 674), (dense, 10, 659), (dense, 10, 644), (dense, 10, 629)],
            [("Field Observations", 17, 704), ("Weather conditions remained stable", 14, 669),
             ("The measurements were taken twice", 14, 649), ("Personnel arrived in the midmorning", 14, 629)],
        ]), title: "Mixed typography.pdf")

        #expect(await model.generateCustomOutline()?.value == true)
        #expect(model.outline.map(\.title) == ["Research Notes", "Field Observations"])
    }

    @Test func replacesSavedChaptersOnlyWhenRegenerationSucceeds() async throws {
        let model = ReaderModel()
        model.open(data: try makePDF([[("Chapter 1 Setup", 18, 700)]]), title: "Recognition.pdf")
        model.saveCustomChapter(title: "Previous title", pageIndex: 0)
        #expect(model.generateCustomOutline() == nil)
        #expect(await model.generateCustomOutline(replacingExisting: true)?.value == true)
        #expect(model.outline.map(\.title) == ["Chapter 1 Setup"])

        model.open(data: try makePDF([[]]), title: "Scanned.pdf")
        model.saveCustomChapter(title: "Manual chapter", pageIndex: 0)
        #expect(await model.generateCustomOutline(replacingExisting: true)?.value == false)
        #expect(model.outline.map(\.title) == ["Manual chapter"])
    }

    @Test func savesEditedChaptersPerFileAndRestoresThemAfterCloseAndRestart() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appending(path: "First.pdf")
        let second = folder.appending(path: "Second.pdf")
        let source = try makePDF([[("Chapter 1 Start", 18, 700)], [("Chapter 2 End", 18, 700)], []])
        try source.write(to: first)
        try source.write(to: second)

        let workspace = ReaderWorkspace(recentDefaults: defaults)
        workspace.open([first, second, first])
        let reader = workspace.activeReader
        #expect(await reader.generateCustomOutline()?.value == true)
        let beginning = try #require(reader.customOutline.first)
        let ending = try #require(reader.customOutline.last)
        reader.saveCustomChapter(title: "Edited", pageIndex: 2, replacing: beginning.id)
        reader.removeCustomChapter(id: ending.id)
        reader.saveCustomChapter(title: "Preface", pageIndex: 0)
        #expect(reader.customOutline.last?.id == beginning.id)
        #expect(reader.customOutline.last?.point == nil)
        #expect(workspace.tabs.first { $0.url == second }?.reader.outline.isEmpty == true)

        workspace.close(try #require(workspace.selectedID))
        let secondReader = workspace.activeReader
        let cancelled = try #require(secondReader.generateCustomOutline())
        workspace.close(try #require(workspace.selectedID))
        #expect(cancelled.isCancelled)
        #expect(await cancelled.value == false)
        #expect(!secondReader.isGeneratingOutline)

        workspace.open([second])
        workspace.open([first])
        #expect(workspace.activeReader.outline.map(\.title) == ["Preface", "Edited"])

        let restarted = ReaderWorkspace(recentDefaults: defaults)
        restarted.openInitialTabs()
        #expect(restarted.activeTab?.url == first)
        #expect(restarted.activeReader.outline.map(\.page) == [0, 2])
        #expect(restarted.activeReader.customOutline.last?.id == beginning.id)
        #expect(restarted.tabs.first { $0.url == second }?.reader.outline.isEmpty == true)
        #expect(try Data(contentsOf: first) == source)

        for entry in restarted.activeReader.customOutline { restarted.activeReader.removeCustomChapter(id: entry.id) }
        let afterDeletion = ReaderWorkspace(recentDefaults: defaults)
        afterDeletion.openInitialTabs()
        #expect(afterDeletion.activeReader.outline.isEmpty)

        afterDeletion.activeReader.saveCustomChapter(title: "Only for the original", pageIndex: 0)
        try makePDF([[("Chapter 1 A different book", 18, 700)], [], []]).write(to: first)
        let afterReplacement = ReaderWorkspace(recentDefaults: defaults)
        afterReplacement.openInitialTabs()
        #expect(afterReplacement.activeReader.outline.isEmpty)
        #expect(await afterReplacement.activeReader.generateCustomOutline()?.value == true)
        #expect(afterReplacement.activeReader.outline.map(\.title) == ["Chapter 1 A different book"])
    }

    private struct Line {
        let text: String
        let size: CGFloat
        let y: CGFloat
        let x: CGFloat
        let bold: Bool

        init(_ text: String, _ size: CGFloat, _ y: CGFloat, x: CGFloat = 56, bold: Bool = false) {
            self.text = text
            self.size = size
            self.y = y
            self.x = x
            self.bold = bold
        }
    }

    private func makePDF(_ pages: [[(text: String, size: CGFloat, y: CGFloat)]]) throws -> Data {
        try makeLayoutPDF(pages.map { page in page.map { Line($0.text, $0.size, $0.y) } })
    }

    private func makeLayoutPDF(_ pages: [[Line]]) throws -> Data {
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        var bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &bounds, nil))
        for page in pages {
            context.beginPDFPage(nil)
            for line in page {
                let font = CTFontCreateWithName((line.bold ? "Helvetica-Bold" : "Helvetica") as CFString, line.size, nil)
                let string = NSAttributedString(string: line.text, attributes: [.font: font])
                context.textPosition = CGPoint(x: line.x, y: line.y)
                CTLineDraw(CTLineCreateWithAttributedString(string), context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }
}
