import SwiftUI
import WebKit

/// Sign-in's web view, which calls `onLoad` each time a page finishes loading. Its cookie store is
/// non-persistent: ytms keeps the only copy of the session, so cookie rotation never leaves a stale
/// twin behind for Google to flag as stolen.
struct SignInWebView: NSViewRepresentable {
    let start: URL
    let userAgent: String
    /// The web view, made.
    let onMake: (WKWebView) -> Void
    let onLoad: (WKWebView) -> Void
    /// A page has begun to show: its address, to show whose it is.
    let onShow: (URL?) -> Void

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.writingToolsBehavior = .none   // for a password, no; and it kept the page long after
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.customUserAgent = userAgent
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: start))
        onMake(web)
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.onLoad = onLoad
        context.coordinator.onShow = onShow
    }

    /// Leaves the page and forgets all it had, for as the sheet closes. macOS can hold on to a web view (Writing Tools
    /// did), and its pages with it: Google's and YouTube Music's stayed, 250 MB each, until ytms quit.
    static func empty(_ web: WKWebView) async {
        web.navigationDelegate = nil
        web.stopLoading()
        web.load(URLRequest(url: URL(string: "about:blank")!))
        for _ in 0..<40 where web.isLoading || web.url?.scheme != "about" {
            try? await Task.sleep(for: .milliseconds(50))
        }
        // The pages gone back from too, which only this lets go of.
        await web.configuration.websiteDataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                            modifiedSince: .distantPast)
    }

    func makeCoordinator() -> Loads { Loads(onLoad: onLoad, onShow: onShow) }

    final class Loads: NSObject, WKNavigationDelegate {
        var onLoad: (WKWebView) -> Void
        var onShow: (URL?) -> Void

        init(onLoad: @escaping (WKWebView) -> Void, onShow: @escaping (URL?) -> Void) {
            self.onLoad = onLoad
            self.onShow = onShow
        }

        func webView(_ web: WKWebView, didCommit navigation: WKNavigation!) { onShow(web.url) }

        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) { onLoad(web) }
    }
}
