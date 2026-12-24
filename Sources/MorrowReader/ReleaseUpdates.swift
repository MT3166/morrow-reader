import AppKit

struct ReaderRelease: Decodable {
    struct Asset: Decodable { let name: String }
    let tagName: String
    let prerelease: Bool
    let draft: Bool?
    let releaseStatus: String?
    let assets: [Asset]

    var version: String { String(tagName.dropFirst()) }
    var installer: String { "MorrowReader-\(version)-macos-arm64.dmg" }

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let release = try decoder.decode(Self.self, from: data)
        guard !release.prerelease, release.draft != true, release.releaseStatus != "pre",
              release.tagName.wholeMatch(of: /^v[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}$/) != nil,
              release.assets.contains(where: { $0.name == release.installer }) else { throw URLError(.badServerResponse) }
        return release
    }

    func newer(than current: String) -> Bool {
        current.compare(version, options: .numeric) == .orderedAscending
    }
}

@MainActor
final class ReleaseUpdates {
    enum Source: String, CaseIterable {
        case atomgit = "AtomGit"
        case github = "GitHub"

        var releases: URL {
            let host = self == .atomgit ? "atomgit.com" : "github.com"
            return URL(string: "https://\(host)/MT3166/morrow-reader/releases")!
        }

        var latest: URL {
            switch self {
            case .atomgit: URL(string: "https://api.atomgit.com/api/v5/repos/MT3166/morrow-reader/releases/latest?type=latest")!
            case .github: URL(string: "https://api.github.com/repos/MT3166/morrow-reader/releases/latest")!
            }
        }
    }

    private var checking = false
    private var manual = false
    private var prompted: String?
    private var timer: Task<Void, Never>?

    func start() {
        guard timer == nil, Bundle.main.bundleURL.pathExtension == "app" else { return }
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            while !Task.isCancelled {
                self?.check(manual: false)
                try? await Task.sleep(for: .seconds(6 * 3600))
            }
        }
    }

    func check(manual requested: Bool = true) {
        guard let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return }
        manual = manual || requested
        guard !checking else { return }
        checking = true
        Task {
            defer { checking = false; manual = false }
            for source in Source.allCases {
                var request = URLRequest(url: source.latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
                request.httpShouldHandleCookies = false
                guard let (data, response) = try? await URLSession.shared.data(for: request),
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      let release = try? ReaderRelease.decode(data) else { continue }
                if !release.newer(than: current) {
                    if manual { notice("当前已是最新版。") }
                    return
                }
                guard manual || (prompted != release.version && NSApp.isActive && NSApp.modalWindow == nil) else { return }
                prompted = release.version
                let alert = NSAlert()
                alert.messageText = "发现新版本 \(release.version)"
                alert.informativeText = "当前版本 \(current)，将通过浏览器下载 macOS 安装包。"
                alert.addButton(withTitle: "从 \(source.rawValue) 下载")
                alert.addButton(withTitle: "暂不更新")
                alert.addButton(withTitle: "GitHub 发布页")
                switch alert.runModal() {
                case .alertFirstButtonReturn:
                    NSWorkspace.shared.open(source.releases.appending(path: "download/\(release.tagName)/\(release.installer)"))
                case .alertThirdButtonReturn: NSWorkspace.shared.open(Source.github.releases)
                default: break
                }
                return
            }
            if manual { notice("无法检查更新。请稍后重试，或从帮助菜单打开发布页面。") }
        }
    }

    private func notice(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
    }
}
