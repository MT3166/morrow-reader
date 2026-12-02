import AppKit
import PDFKit
import Testing
@testable import MorrowReader

@MainActor
struct ReaderWorkspaceTests {
    @Test func opensMultipleFilesAndReusesIdenticalPaths() throws {
        try withPDFs { first, second in
            let workspace = ReaderWorkspace()
            workspace.open([first, second])
            #expect(workspace.tabs.map(\.reader.title) == ["Chapter.pdf", "Chapter.pdf"])
            #expect(workspace.activeTab?.url == second)

            workspace.open([first])
            #expect(workspace.tabs.count == 2)
            #expect(workspace.activeTab?.url == first)
        }
    }

    @Test func recordsSuccessfulOpensInOrderAcrossWorkspaces() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try withPDFs { first, second in
            let workspace = ReaderWorkspace(recentDefaults: defaults)
            workspace.openInitialTabs()
            workspace.open([first, second])
            #expect(workspace.recentPDFs == [second, first])
            workspace.open([first.deletingLastPathComponent().appending(path: "Missing.pdf")])
            #expect(workspace.recentPDFs == [second, first])

            let original = try #require(workspace.tabs.first(where: { $0.url == first }))
            workspace.select(original.id)
            #expect(workspace.recentPDFs == [second, first])
            workspace.open([first])
            #expect(workspace.activeTab?.id == original.id)
            #expect(workspace.recentPDFs == [first, second])

            let restarted = ReaderWorkspace(recentDefaults: defaults)
            #expect(restarted.recentPDFs == [first, second])
            restarted.open([second])
            #expect(restarted.activeTab?.url == second)
            #expect(restarted.recentPDFs == [second, first])
        }
    }

    @Test func restoresTabOrderSelectionAndEachViewportAtLaunch() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try withPDFs { first, second in
            let workspace = ReaderWorkspace(recentDefaults: defaults)
            workspace.open([first, second])
            try withCanvas(workspace.activeReader) { _ in
                workspace.activeReader.controls.setZoom(2)
                workspace.activeReader.controls.go(toPage: 2)
                workspace.select(try #require(workspace.tabs.first?.id))
            }
            withCanvas(workspace.activeReader) { _ in
                workspace.activeReader.controls.setZoom(1.5)
                workspace.activeReader.controls.go(toPage: 1)
                workspace.saveActivePresentation()
            }

            let restarted = ReaderWorkspace(recentDefaults: defaults)
            restarted.openInitialTabs()
            restarted.openInitialTabs()
            #expect(restarted.tabs.map(\.url) == [first, second])
            #expect(restarted.activeTab?.url == first)
            #expect(restarted.tabs.map(\.reader.page) == [1, 2])
            #expect(restarted.tabs.map(\.reader.zoom) == [1.5, 2])
            #expect(restarted.recentPDFs == [second, first])
        }
    }

    @Test func startupSkipsMissingAndClosedTabsAndCanOpenAnExplicitFile() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try withPDFs { first, second in
            let workspace = ReaderWorkspace(recentDefaults: defaults)
            let closed = first.deletingLastPathComponent().appending(path: "Closed.pdf")
            try FileManager.default.copyItem(at: first, to: closed)
            workspace.open([first, second, closed])
            workspace.close(try #require(workspace.selectedID))
            try FileManager.default.removeItem(at: second)

            let restarted = ReaderWorkspace(recentDefaults: defaults)
            restarted.openInitialTabs()
            #expect(restarted.tabs.map(\.url) == [first])
            #expect(restarted.activeTab?.url == first)
            #expect(restarted.activeReader.errorMessage?.contains(second.lastPathComponent) == true)
            #expect(restarted.tabs.allSatisfy { $0.reader.document != nil || $0.reader.passwordTitle != nil })

            let openedFromFinder = ReaderWorkspace(recentDefaults: defaults)
            openedFromFinder.open([first, closed])
            openedFromFinder.openInitialTabs()
            #expect(openedFromFinder.tabs.map(\.url) == [first, closed])
            #expect(openedFromFinder.activeTab?.url == closed)
        }
    }

    @Test func encryptedTabsComeBackAsUnlockableTabsAtLaunch() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try withPDFs { first, second in
            let sample = try #require(PDFDocument(url: second))
            let encrypted = try #require(sample.dataRepresentation(options: [
                PDFDocumentWriteOption.ownerPasswordOption.rawValue: "owner-password",
                PDFDocumentWriteOption.userPasswordOption.rawValue: "reader-password"
            ]))
            try encrypted.write(to: second)

            let workspace = ReaderWorkspace(recentDefaults: defaults)
            workspace.open([first, second])
            workspace.cancelUnlock(workspace.selectedID)
            workspace.openInitialTabs()
            #expect(workspace.tabs.map(\.url) == [first])

            workspace.open([second])
            let restarted = ReaderWorkspace(recentDefaults: defaults)
            restarted.openInitialTabs()
            #expect(restarted.tabs.map(\.url) == [first, second])
            #expect(restarted.activeReader.document == nil)
            #expect(restarted.activeReader.passwordTitle == second.lastPathComponent)
            #expect(restarted.activeReader.errorMessage == nil)
            restarted.unlock(restarted.selectedID, with: "reader-password")
            #expect(restarted.activeReader.document != nil)
        }
    }

    @Test func restoresViewportAfterClosingATabAndRestarting() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try withPDFs { first, second in
            let workspace = ReaderWorkspace(recentDefaults: defaults)
            workspace.open([first])
            let original = workspace.activeReader
            try withCanvas(original) { view in
                original.controls.setZoom(1.75)
                let page = try #require(view.document?.page(at: 2))
                view.go(to: PDFDestination(page: page, at: CGPoint(x: 95, y: 610)))
                let clip = try #require(view.documentView?.enclosingScrollView?.contentView)
                clip.scroll(to: CGPoint(x: clip.bounds.minX + 25, y: clip.bounds.minY + 180))
                let origin = clip.bounds.origin
                #expect(origin.x > 0)
                #expect(original.document?.index(for: try #require(view.currentPage)) == 2)

                workspace.close(try #require(workspace.selectedID))
                workspace.open([first])
                #expect(workspace.activeReader.page == 2)
                #expect(workspace.activeReader.zoom == 1.75)

                let restarted = ReaderWorkspace(recentDefaults: defaults)
                restarted.open([second, first])
                let untouched = try #require(restarted.tabs.first(where: { $0.url == second }))
                #expect(untouched.reader.readingPosition == nil)
                try withCanvas(restarted.activeReader) { restored in
                    let restoredClip = try #require(restored.documentView?.enclosingScrollView?.contentView)
                    #expect(restored.scaleFactor == 1.75)
                    #expect(abs(restoredClip.bounds.origin.x - origin.x) < 1)
                    #expect(abs(restoredClip.bounds.origin.y - origin.y) < 1)
                }
            }
        }
    }

    @Test func preservesFitModeAndClampsPositionWhenTheFileHasFewerPages() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try withPDFs { first, _ in
            let workspace = ReaderWorkspace(recentDefaults: defaults)
            workspace.open([first])
            try withCanvas(workspace.activeReader) { view in
                workspace.activeReader.controls.fit()
                workspace.activeReader.controls.go(toPage: 2)
                #expect(view.currentPage === view.document?.page(at: 2))
                workspace.close(try #require(workspace.selectedID))
            }

            let shortened = try #require(PDFDocument(url: first))
            for index in (1..<shortened.pageCount).reversed() { shortened.removePage(at: index) }
            try #require(shortened.dataRepresentation()).write(to: first)

            let restarted = ReaderWorkspace(recentDefaults: defaults)
            restarted.open([first])
            #expect(restarted.activeReader.page == 0)
            let position = try #require(restarted.activeReader.readingPosition)
            #expect(position.fitsWidth)
            try withCanvas(restarted.activeReader) { view in
                let page = try #require(view.document?.page(at: 0))
                #expect(view.autoScales)
                #expect(view.currentPage === page)
            }
        }
    }

    @Test func capsHistoryAndCanClearItWithoutClosingDocuments() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try withPDFs { first, _ in
            let data = try Data(contentsOf: first)
            let files = try (1...11).map { index in
                let url = first.deletingLastPathComponent().appending(path: "PDF \(index).pdf")
                try data.write(to: url)
                return url
            }
            let workspace = ReaderWorkspace(recentDefaults: defaults)
            workspace.open(files)
            #expect(workspace.recentPDFs == Array(files.reversed().prefix(10)))
            workspace.clearRecentPDFs()
            #expect(workspace.recentPDFs.isEmpty)
            #expect(workspace.tabs.count == 11)
            let restarted = ReaderWorkspace(recentDefaults: defaults)
            restarted.openInitialTabs()
            #expect(restarted.recentPDFs.isEmpty)
            #expect(restarted.tabs.map(\.url) == files.map(Optional.some))
            for tab in restarted.tabs { restarted.close(tab.id) }
            let empty = ReaderWorkspace(recentDefaults: defaults)
            empty.openInitialTabs()
            #expect(empty.tabs.isEmpty)
        }
    }

    @Test func switchingPreservesPageZoomAndPendingTranslationInEachTab() throws {
        try withPDFs { first, second in
            let workspace = ReaderWorkspace(approvedProviders: [.bilibili])
            workspace.open([first])
            let original = try #require(workspace.activeTab)
            original.reader.page = 2
            original.reader.zoom = 1.5
            original.reader.select("A phrase in the first PDF.", page: 2)
            let request = try #require(original.reader.request)
            original.reader.resolve("第一份文档的译文", for: request.id)

            workspace.open([second])
            #expect(workspace.activeReader.page == 0)
            #expect(workspace.activeReader.zoom == 1)
            #expect(workspace.activeReader.selection == nil)
            #expect(workspace.activeReader.translation == .idle)

            workspace.select(original.id)
            #expect(workspace.activeReader.page == 2)
            #expect(workspace.activeReader.zoom == 1.5)
            #expect(workspace.activeReader.selection?.text == "A phrase in the first PDF.")
            #expect(workspace.activeReader.translation == .translated("第一份文档的译文"))
        }
    }

    @Test func closingTheActiveTabSelectsItsNeighborAndClosingTheLastTabShowsTheEmptyReader() throws {
        try withPDFs { first, second in
            let workspace = ReaderWorkspace()
            workspace.openSample()
            let sample = try #require(workspace.activeTab)
            workspace.open([first, second])
            let left = workspace.tabs[1]
            let right = workspace.tabs[2]
            workspace.select(left.id)
            workspace.close(left.id)
            #expect(workspace.activeTab?.id == right.id)
            workspace.close(right.id)
            #expect(workspace.activeTab?.id == sample.id)
            workspace.close(sample.id)
            #expect(workspace.tabs.isEmpty)
            #expect(workspace.activeReader.document == nil)
            workspace.openInitialTabs()
            #expect(workspace.tabs.isEmpty)
        }
    }

    @Test func unreadableFileDoesNotReplaceAnOpenTab() throws {
        try withPDFs { first, _ in
            let workspace = ReaderWorkspace()
            workspace.open([first])
            let current = try #require(workspace.activeTab)
            let missing = first.deletingLastPathComponent().appending(path: "Missing.pdf")
            workspace.open([missing])
            #expect(workspace.tabs.count == 1)
            #expect(workspace.activeTab?.id == current.id)
            #expect(workspace.activeReader.errorMessage?.contains("Missing.pdf") == true)
        }
    }

    @Test func changingProviderInOneTabAppliesWhenReturningToAnother() throws {
        try withPDFs { first, second in
            let workspace = ReaderWorkspace(approvedProviders: [.bilibili])
            workspace.open([first, second])
            let original = workspace.tabs[0]
            workspace.select(original.id)
            original.reader.select("Selected text", page: 0)
            let oldRequest = try #require(original.reader.request)
            workspace.cycle(1)
            workspace.activeReader.useTranslationProvider(.google)
            workspace.activeReader.enableTranslation()
            workspace.cycle(-1)
            #expect(workspace.activeReader.request?.provider == .google)
            #expect(workspace.activeReader.request?.id != oldRequest.id)
        }
    }

    @Test func encryptedPDFUnlocksInItsOwnTabAndCanBeCancelled() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try withPDFs { first, second in
            let sample = try #require(PDFDocument(url: second))
            let encryptedData = try #require(sample.dataRepresentation(options: [
                PDFDocumentWriteOption.ownerPasswordOption.rawValue: "owner-password",
                PDFDocumentWriteOption.userPasswordOption.rawValue: "reader-password"
            ]))
            try encryptedData.write(to: second)

            let workspace = ReaderWorkspace(recentDefaults: defaults)
            workspace.open([first, second])
            let pending = try #require(workspace.activeTab)
            #expect(pending.reader.passwordTitle == "Chapter.pdf")
            #expect(workspace.recentPDFs == [first])
            workspace.unlock(pending.id, with: "wrong-password")
            #expect(pending.reader.passwordError != nil)
            #expect(pending.reader.document == nil)
            #expect(workspace.recentPDFs == [first])
            workspace.cancelUnlock(pending.id)
            #expect(workspace.tabs.count == 1)
            #expect(workspace.activeTab?.url == first)
            #expect(workspace.recentPDFs == [first])

            workspace.open([second])
            workspace.unlock(workspace.selectedID, with: "reader-password")
            #expect(workspace.activeReader.pageCount == 4)
            #expect(workspace.activeReader.passwordTitle == nil)
            #expect(workspace.tabs.count == 2)
            #expect(workspace.recentPDFs == [second, first])

            try withCanvas(workspace.activeReader) { view in
                workspace.activeReader.controls.setZoom(2)
                workspace.activeReader.controls.go(toPage: 1)
                workspace.close(try #require(workspace.selectedID))
                #expect(view.scaleFactor == 2)
            }
            workspace.open([second])
            #expect(workspace.activeReader.document == nil)
            workspace.unlock(workspace.selectedID, with: "reader-password")
            #expect(workspace.activeReader.page == 1)
            #expect(workspace.activeReader.zoom == 2)

            let restarted = ReaderWorkspace(recentDefaults: defaults)
            restarted.openInitialTabs()
            #expect(restarted.tabs.map(\.url) == [first, second])
            #expect(restarted.activeTab?.url == second)
            #expect(restarted.activeReader.document == nil)
            restarted.unlock(restarted.selectedID, with: "reader-password")
            #expect(restarted.activeReader.page == 1)
            #expect(restarted.activeReader.zoom == 2)
        }
    }

    @Test func capturesPDFKitPositionAndSelectionBeforeSwitching() throws {
        _ = NSApplication.shared
        try withPDFs { first, second in
            let workspace = ReaderWorkspace()
            workspace.open([first])
            let starting = workspace.activeReader
            let document = try #require(starting.document)
            let view = ReaderPDFView(frame: NSRect(x: 0, y: 0, width: 640, height: 450))
            view.document = document
            view.displayMode = .singlePageContinuous
            view.maxScaleFactor = PDFControls.maximumZoom
            view.scaleFactor = 1.5
            let page = try #require(document.page(at: 2))
            view.go(to: PDFDestination(page: page, at: CGPoint(x: 40, y: 560)))
            let selection = try #require(document.findString("Meaning travels", withOptions: []).first)
            view.setCurrentSelection(selection, animate: false)
            starting.controls.view = view

            workspace.open([second])

            let position = try #require(starting.readingPosition)
            #expect(position.scale == 1.5)
            #expect(position.destination?.page === page)
            #expect(position.selection?.string == "Meaning travels")
        }
    }

    private func withPDFs(_ run: (URL, URL) throws -> Void) throws {
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let folderA = temp.appending(path: "Folder A")
        let folderB = temp.appending(path: "Folder B")
        try FileManager.default.createDirectory(at: folderA, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        try FileManager.default.createDirectory(at: folderB, withIntermediateDirectories: true)
        let first = folderA.appending(path: "Chapter.pdf").resolvingSymlinksInPath()
        let second = folderB.appending(path: "Chapter.pdf").resolvingSymlinksInPath()
        let sample = ReaderModel()
        sample.openSample()
        let data = try #require(sample.document?.dataRepresentation())
        try data.write(to: first)
        try data.write(to: second)
        try run(first, second)
    }

    private func withCanvas(_ model: ReaderModel, _ run: (ReaderPDFView) throws -> Void) rethrows {
        _ = NSApplication.shared
        let frame = NSRect(x: 0, y: 0, width: 600, height: 500)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = ReaderPDFView(frame: frame)
        view.displayMode = .singlePageContinuous
        view.minScaleFactor = PDFControls.minimumZoom
        view.maxScaleFactor = PDFControls.maximumZoom
        window.contentView = view
        model.controls.view = view
        let coordinator = PDFCanvas.Coordinator(model: model)
        coordinator.connect(to: view)
        coordinator.installDocument(in: view)
        view.layoutSubtreeIfNeeded()
        try run(view)
    }
}
