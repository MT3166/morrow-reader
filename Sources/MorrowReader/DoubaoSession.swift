import CryptoKit
import Foundation
import Observation
import WebKit

@MainActor @Observable
final class DoubaoSession: NSObject, WKHTTPCookieStoreObserver {
    nonisolated static let signInURL = URL(string: "https://www.doubao.com/")!
    nonisolated static let endpoint = signInURL.appending(path: "samantha/plugin/stream_article_translate")
    static let shared = DoubaoSession(dataStore: WKWebsiteDataStore(
        forIdentifier: UUID(uuidString: "1675255B-1C96-4B0E-A4C6-D70C7B0DE208")!))

    let dataStore: WKWebsiteDataStore
    private(set) var isSignedIn = false
    private(set) var revision = 0
    @ObservationIgnored private var identity: SHA256.Digest?
    @ObservationIgnored private var rejectedIdentity: SHA256.Digest?

    init(dataStore: WKWebsiteDataStore) {
        self.dataStore = dataStore
        super.init()
    }

    func observeCookies() {
        dataStore.httpCookieStore.add(self)
    }

    func stopObservingCookies() {
        dataStore.httpCookieStore.remove(self)
    }

    nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        Task { @MainActor in await refresh() }
    }

    func refresh() async {
        let cookies = Self.translationCookies(from: await cookiesInStore())
        updateIdentity(Self.sessionIdentity(for: cookies))
    }

    func authenticate(_ request: URLRequest) async throws -> (request: URLRequest, identity: SHA256.Digest) {
        guard let url = request.url, url.scheme == Self.endpoint.scheme, url.host() == Self.endpoint.host(),
              url.path() == Self.endpoint.path(), url.port == nil, url.user() == nil, url.password() == nil,
              url.fragment() == nil, request.httpMethod == "POST" else { throw TranslationAPI.Failure.invalidEndpoint }
        let cookies = Self.translationCookies(from: await cookiesInStore())
        try Task.checkCancellation()
        let current = Self.sessionIdentity(for: cookies)
        updateIdentity(current)
        guard let current, current != rejectedIdentity else { throw TranslationAPI.Failure.signInRequired }
        var outgoing = request
        for (name, value) in HTTPCookie.requestHeaderFields(with: cookies) {
            outgoing.setValue(value, forHTTPHeaderField: name)
        }
        return (outgoing, current)
    }

    func reject(_ identity: SHA256.Digest) {
        guard self.identity == identity, rejectedIdentity != identity else { return }
        rejectedIdentity = identity
        isSignedIn = false
        revision += 1
    }

    static func translationCookies(from cookies: [HTTPCookie], now: Date = .now) -> [HTTPCookie] {
        let host = "www.doubao.com"
        let path = endpoint.path()
        return cookies.filter { cookie in
            let domain = cookie.domain.lowercased()
            let matchesDomain = domain == host || (domain == ".doubao.com" && host.hasSuffix(domain)) || domain == ".\(host)"
            let prefix = cookie.path.hasSuffix("/") ? cookie.path : cookie.path + "/"
            return matchesDomain && (path == cookie.path || path.hasPrefix(prefix)) &&
                (cookie.expiresDate.map { $0 > now } ?? true)
        }.sorted { $0.path.count > $1.path.count }
    }

    private func cookiesInStore() async -> [HTTPCookie] {
        await dataStore.httpCookieStore.allCookies()
    }

    private static func sessionIdentity(for cookies: [HTTPCookie]) -> SHA256.Digest? {
        let sessions = cookies.filter { ["sessionid", "sessionid_ss"].contains($0.name) && !$0.value.isEmpty }
        guard !sessions.isEmpty else { return nil }
        let fingerprint = sessions.map { "\($0.domain)\t\($0.path)\t\($0.name)\t\($0.value)" }.sorted().joined(separator: "\n")
        return SHA256.hash(data: Data(fingerprint.utf8))
    }

    private func updateIdentity(_ current: SHA256.Digest?) {
        guard current != identity else { return }
        identity = current
        isSignedIn = current != nil && current != rejectedIdentity
        revision += 1
    }
}
