import Foundation
import Testing
import WebKit
@testable import MorrowReader

@MainActor
struct DoubaoSessionTests {
    @Test func sessionCookiesAreLimitedToTheTranslationEndpoint() throws {
        let current = try makeCookie()
        let unrelated = try makeCookie(domain: "example.test")
        let sibling = try makeCookie(domain: "chat.doubao.com")
        let wrongPath = try makeCookie(path: "/account")
        let expired = try makeCookie(expires: .distantPast)
        let samePathPrefix = try makeCookie(path: "/samantha/plugins")
        #expect(DoubaoSession.translationCookies(from: [current, unrelated, sibling, wrongPath, expired, samePathPrefix]) == [current])
    }

    @Test func loginAloneDoesNotGrantApprovalAndExpiredSessionsStopRequests() async throws {
        let account = DoubaoSession(dataStore: .nonPersistent())
        let model = ReaderModel(translationProvider: .doubao, doubaoSession: account)
        model.select("Test selection", page: 0)
        model.enableTranslation()
        #expect(model.request == nil)
        let previouslyApproved = ReaderModel(translationProvider: .doubaoVolc, approvedProviders: [.doubaoVolc],
                                             doubaoSession: account)
        previouslyApproved.select("Test selection", page: 0)
        #expect(previouslyApproved.request == nil)

        let cookie = try makeCookie()
        await account.dataStore.httpCookieStore.setCookie(cookie)
        await account.refresh()
        #expect(account.isSignedIn)
        #expect(model.request == nil)
        #expect(!model.isTranslationEnabled)
        previouslyApproved.refreshDoubaoTranslation()
        #expect(previouslyApproved.request?.provider == .doubaoVolc)
        model.enableTranslation()
        #expect(model.request?.provider == .doubao)

        let request = try TranslationAdapters.request("Test selection", provider: .doubaoMicrosoft)
        let authenticated = try await account.authenticate(request)
        #expect(authenticated.request.value(forHTTPHeaderField: "Cookie") == "sessionid=fixture")
        account.reject(authenticated.identity)
        model.refreshDoubaoTranslation()
        #expect(model.request == nil)
        #expect(!model.isTranslationEnabled)
        await account.refresh()
        #expect(!account.isSignedIn)

        let renewed = try makeCookie(value: "renewed-fixture")
        await account.dataStore.httpCookieStore.setCookie(renewed)
        await account.refresh()
        model.refreshDoubaoTranslation()
        account.reject(authenticated.identity)
        #expect(model.isTranslationEnabled)
        #expect(model.request?.provider == .doubao)

        let otherEndpoint = URLRequest(url: try #require(URL(string: "https://example.test/translate")))
        await #expect(throws: TranslationAPI.Failure.invalidEndpoint) {
            try await account.authenticate(otherEndpoint)
        }
    }

    private func makeCookie(domain: String = ".doubao.com", path: String = "/", expires: Date = .now.addingTimeInterval(3600),
                            value: String = "fixture") throws -> HTTPCookie {
        try #require(HTTPCookie(properties: [
            .name: "sessionid", .value: value, .domain: domain, .path: path, .expires: expires, .secure: "TRUE",
        ]))
    }
}
