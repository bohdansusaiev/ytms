import SwiftUI
import WebKit

/// Google sign-in, in a web view inside ytms. Once the page lands on music.youtube.com signed in,
/// it hands back that site's cookies as one `Cookie` header.
struct SignInView: View {
    let onSignedIn: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var done = false
    @State private var web = Web()
    /// The page shown: whom a password typed into it goes to.
    @State private var page: URL?

    static let start = URL(string:
        "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F")!
    /// WebKit's own user agent has no "Version/… Safari/…", so Google and YouTube Music treat it as an
    /// unknown browser. Say it's Safari, which is the engine it is.
    static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) "
        + "Version/26.0 Safari/605.1.15"

    var body: some View {
        VStack(spacing: 0) {
            Label(page?.host() ?? "Loading…", systemImage: page?.scheme == "https" ? "lock.fill" : "lock.open")
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.head)   // the end of an address says whose it is
                .frame(maxWidth: .infinity)
                .padding(8)
            Divider()
            SignInWebView(start: Self.start, userAgent: Self.userAgent, onMake: { web.view = $0 },
                          onLoad: finishIfSignedIn, onShow: { page = $0 })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Text("ytms keeps each account’s session in your Keychain, on this Mac only.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel, action: close)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 480, height: 700)
        .onDisappear(perform: empty)   // closed some other way
    }

    private func close() {
        empty()
        dismiss()
    }

    private func empty() {
        guard let view = web.view else { return }
        web.view = nil
        Task { await SignInWebView.empty(view) }
    }

    @MainActor private final class Web { weak var view: WKWebView? }

    private func finishIfSignedIn(_ web: WKWebView) {
        guard !done, web.url?.host == "music.youtube.com" else { return }
        Task {
            let cookies = await web.configuration.websiteDataStore.httpCookieStore.allCookies()
                .filter { Self.applies($0.domain, to: "music.youtube.com") }
            // Landing there signed out also gets here; only a signed-in session has SAPISID.
            guard !done, cookies.contains(where: { $0.name == "SAPISID" }) else { return }
            done = true
            onSignedIn(cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; "))
            close()
        }
    }

    /// Whether a cookie set for `domain` (".youtube.com", "music.youtube.com") is sent to `host`.
    static func applies(_ domain: String, to host: String) -> Bool {
        let domain = domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        return !domain.isEmpty && (host == domain || host.hasSuffix("." + domain))
    }
}
