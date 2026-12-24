import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct MorrowReaderApp: App {
    @NSApplicationDelegateAdaptor(ReaderAppDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow
    private var workspace: ReaderWorkspace { delegate.workspace }
    private var reader: ReaderModel { workspace.activeReader }

    var body: some Scene {
        let recentPDFs = workspace.recentPDFs
        Window("Morrow Reader", id: "reader") {
            ReaderWindow(workspace: workspace, openPDFs: openPDFs)
                .frame(minWidth: 860, minHeight: 520)
                .onAppear {
                    workspace.openInitialTabs()
                    if ProcessInfo.processInfo.environment["MORROW_VERIFY_PACKAGED_APP"] == "1" {
                        workspace.openSample()
                        Task { @MainActor in
                            let catalog = SharedTranslation.providers
                            guard Bundle.main.bundleURL.pathExtension == "app",
                                  ["google", "bing", "bilibili"].allSatisfy({ catalog[$0] != nil }) else { exit(EXIT_FAILURE) }
                            for _ in 0..<100 {
                                try? await Task.sleep(for: .milliseconds(100))
                                if let view = reader.controls.view, view.window?.isVisible == true,
                                   reader.isSample, reader.pageCount > 0, view.document === reader.document,
                                   !view.visiblePages.isEmpty {
                                    print("MORROW_READY: visible PDF window and translation catalog")
                                    exit(EXIT_SUCCESS)
                                }
                            }
                            exit(EXIT_FAILURE)
                        }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
                    if (notification.object as? NSWindow)?.identifier?.rawValue == "reader" {
                        workspace.saveActivePresentation()
                    }
                }
                .onChange(of: reader.translationProvider) {
                    UserDefaults.standard.set(reader.translationProvider.rawValue, forKey: "translationProvider")
                }
                .onChange(of: reader.approvedProviders) {
                    UserDefaults.standard.set(reader.approvedProviders.map(\.rawValue).sorted(), forKey: "approvedTranslationProviders")
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 780)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") { delegate.updates.check() }
            }
            CommandGroup(after: .help) {
                Link("发布页面（AtomGit）", destination: ReleaseUpdates.Source.atomgit.releases)
                Link("GitHub 备用下载", destination: ReleaseUpdates.Source.github.releases)
            }
            CommandGroup(replacing: .newItem) {
                Button("打开 PDF…", action: openPDFs).keyboardShortcut("o")
                Menu("最近打开") {
                    if recentPDFs.isEmpty {
                        Text("没有最近打开的 PDF")
                    } else {
                        ForEach(recentPDFs, id: \.self) { url in
                            Button(recentFileTitle(url, among: recentPDFs)) {
                                workspace.open([url])
                                openWindow(id: "reader")
                            }
                        }
                        Divider()
                        Button("清除记录") { workspace.clearRecentPDFs() }
                    }
                }
                Button("打开阅读示例") { workspace.openSample() }
            }
            CommandGroup(replacing: .saveItem) {
                Button("关闭标签") {
                    if let id = workspace.selectedID { workspace.close(id) }
                }
                .keyboardShortcut("w")
                .disabled(workspace.activeTab == nil || workspace.activeReader.passwordTitle != nil)
                Button("关闭窗口") { NSApp.keyWindow?.performClose(nil) }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
            }
            CommandGroup(after: .textEditing) {
                Button("在 PDF 中查找…") {
                    NotificationCenter.default.post(name: .readerFindRequested, object: nil)
                }
                .keyboardShortcut("f")
                .disabled(reader.document == nil)
            }
            CommandGroup(after: .windowList) {
                Button("上一个 PDF 标签") { workspace.cycle(-1) }
                    .keyboardShortcut(.tab, modifiers: [.control, .shift])
                    .disabled(workspace.tabs.count < 2 || workspace.activeReader.passwordTitle != nil)
                Button("下一个 PDF 标签") { workspace.cycle(1) }
                    .keyboardShortcut(.tab, modifiers: .control)
                    .disabled(workspace.tabs.count < 2 || workspace.activeReader.passwordTitle != nil)
            }
            CommandGroup(after: .toolbar) {
                Button("放大 PDF") { reader.controls.zoomIn() }
                    .keyboardShortcut("=")
                    .disabled(reader.document == nil || reader.zoom >= PDFControls.maximumZoom - 0.001)
                Button("缩小 PDF") { reader.controls.zoomOut() }
                    .keyboardShortcut("-")
                    .disabled(reader.document == nil || reader.zoom <= PDFControls.minimumZoom + 0.001)
                Menu("缩放比例") {
                    PDFZoomLevels(controls: reader.controls, currentScale: reader.zoom)
                }
                .disabled(reader.document == nil)
                Button("实际大小") { reader.controls.setZoom(1) }
                    .keyboardShortcut("0")
                    .disabled(reader.document == nil)
                Button("适合宽度") { reader.controls.fit() }
                    .disabled(reader.document == nil)
            }
        }
    }

    private func openPDFs() { showPDFPicker(onOpen: workspace.open) }

    private func recentFileTitle(_ url: URL, among recentPDFs: [URL]) -> String {
        let name = url.lastPathComponent
        guard recentPDFs.contains(where: { $0 != url && $0.lastPathComponent == name }) else { return name }
        return "\(name) — \(url.deletingLastPathComponent().path)"
    }
}

@MainActor
final class ReaderAppDelegate: NSObject, NSApplicationDelegate {
    let updates = ReleaseUpdates()
    let workspace: ReaderWorkspace
    private var titlebarMonitor: WindowTitlebarMonitor?

    override init() {
        let provider = UserDefaults.standard.string(forKey: "translationProvider")
            .flatMap(TranslationProvider.init(rawValue:)) ?? .bilibili
        let approved = Set((UserDefaults.standard.stringArray(forKey: "approvedTranslationProviders") ?? [])
            .compactMap(TranslationProvider.init(rawValue:)))
        let settings = provider.isConfigurable ? (try? TranslationSettingsStore().configuration(for: provider)) ?? .init() : .init()
        workspace = ReaderWorkspace(translationProvider: provider, approvedProviders: approved,
                                    translationSettings: settings, recentDefaults: .standard)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        updates.start()
        titlebarMonitor = WindowTitlebarMonitor()
        DoubaoSession.shared.observeCookies()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        workspace.open(urls)
        application.windows.first { $0.identifier?.rawValue == "reader" }?.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        workspace.saveActivePresentation()
        titlebarMonitor?.stop()
        DoubaoSession.shared.stopObservingCookies()
    }
}

@MainActor
private func showPDFPicker(onOpen: @escaping ([URL]) -> Void) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf]
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = false
    panel.prompt = "打开"
    if let window = NSApp.keyWindow {
        panel.beginSheetModal(for: window) { response in
            if response == .OK { onOpen(panel.urls) }
        }
    } else {
        panel.begin { response in
            if response == .OK { onOpen(panel.urls) }
        }
    }
}
