import Foundation
import Testing
import WebKit
@testable import ytms

/// Signing in left Google's and YouTube Music's pages in memory, 500 MB of them, until ytms quit.
@MainActor struct SignInMemoryTests {
    /// As macOS may, this holds on to the web view: its page and cookies go all the same.
    @Test func nothingOfItStaysThoughTheWebViewDoes() async throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: configuration)
        let cookies = configuration.websiteDataStore.httpCookieStore
        let cookie = try #require(HTTPCookie(properties: [.name: "SAPISID", .value: "secret", .domain: ".a.test", .path: "/"]))
        await cookies.setCookie(cookie)
        web.loadHTMLString("<h1>Sign in</h1>", baseURL: URL(string: "https://a.test/"))
        for _ in 0..<200 where web.isLoading { try await Task.sleep(for: .milliseconds(25)) }
        #expect(web.url?.host() == "a.test")
        #expect(await cookies.allCookies().count == 1)

        await SignInWebView.empty(web)
        #expect(web.url?.absoluteString == "about:blank")
        #expect(await cookies.allCookies().isEmpty)
    }
}
