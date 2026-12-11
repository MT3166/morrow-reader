import SwiftUI
import WebKit

struct DoubaoSignInView: View {
    let session: DoubaoSession
    @Environment(\.dismiss) private var dismiss
    @State private var loadFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("登录豆包").font(.headline)
                    Text("www.doubao.com").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(14)
            Divider()
            if loadFailed {
                ContentUnavailableView {
                    Label("无法打开豆包登录页面", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("请检查网络连接后重试。")
                } actions: {
                    Button("重新加载") { loadFailed = false }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                DoubaoSignInPage(dataStore: session.dataStore, loadFailed: $loadFailed)
            }
        }
        .frame(minWidth: 560, idealWidth: 780, minHeight: 410, idealHeight: 570)
        .onChange(of: session.isSignedIn) { _, signedIn in
            if signedIn { dismiss() }
        }
    }
}

private struct DoubaoSignInPage: NSViewRepresentable {
    let dataStore: WKWebsiteDataStore
    @Binding var loadFailed: Bool

    func makeCoordinator() -> Coordinator { Coordinator(loadFailed: $loadFailed) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: DoubaoSession.signInURL))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        private let loadFailed: Binding<Bool>

        init(loadFailed: Binding<Bool>) { self.loadFailed = loadFailed }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard navigationAction.targetFrame?.isMainFrame != false else { return .allow }
            guard let url = navigationAction.request.url, url.scheme == "https", url.port == nil,
                  url.user() == nil, url.password() == nil, let host = url.host()?.lowercased(),
                  host == "doubao.com" || host.hasSuffix(".doubao.com"),
                  navigationAction.targetFrame != nil else { return .cancel }
            return .allow
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            if (error as? URLError)?.code != .cancelled { loadFailed.wrappedValue = true }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            if (error as? URLError)?.code != .cancelled { loadFailed.wrappedValue = true }
        }
    }
}
