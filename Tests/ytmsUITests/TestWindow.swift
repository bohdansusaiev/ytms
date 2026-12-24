import AppKit
import ObjectiveC
import SwiftUI
import YTMKit
import Testing
@testable import TestSupport
@testable import ytms

/// Every test with a window, one after another: they share the process's settings and `FakeYouTube`.
@MainActor @Suite(.serialized) struct WindowTests {
    /// And one run after another on one Mac, whichever folder it's from: they'd share the settings and the account's files.
    /// Runs with homes of their own share neither, and go side by side: `CFFIXED_USER_HOME`, and for the settings, which
    /// macOS otherwise keeps in one process for all, `__CFPREFERENCES_AVOID_DAEMON=1`.
    private static let turn = flock(open(folder + "/ytms-ui-tests.lock", O_CREAT | O_RDWR, 0o600), LOCK_EX)
    private static let folder = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] ?? NSTemporaryDirectory()

    init() { _ = Self.turn }
}

/// ytms's real main window, signed in to `FakeYouTube`'s account: the app's own views, player and requests. It's
/// never on screen, so it takes nothing from whoever runs the tests.
@MainActor final class TestWindow {
    let window: NSWindow
    let account: Account
    let player: Player
    private let savedSettings: [String: Any]
    private static let settings = ProcessInfo.processInfo.processName

    /// Runs `body` with a window on `library`, then puts the settings back and deletes what the app kept on disk.
    /// Without `animates`, every change is there at once: half a second less for each page opened.
    static func with(_ library: FakeYouTube.Library, size: NSSize = NSSize(width: 1280, height: 800),
                     scrollBars: NSScroller.Style = .legacy, signedIn: Bool = true,
                     animates: Bool = false, player: PlayerStyle = .toolbar,
                     _ body: (TestWindow) async throws -> Void) async throws {
        ScrollBars.use(scrollBars)
        let window = try await TestWindow(library, size: size, signedIn: signedIn, animates: animates, style: player)
        do { try await body(window) } catch {
            window.close()
            throw error
        }
        window.close()
    }

    private init(_ library: FakeYouTube.Library, size: NSSize, signedIn: Bool, animates: Bool,
                 style: PlayerStyle) async throws {
        URLProtocol.registerClass(FakeYouTube.self)
        YouTubeConnection.pretend = [FakeYouTube.self]
        FakeYouTube.library = library
        let defaults = UserDefaults.standard
        savedSettings = defaults.persistentDomain(forName: Self.settings) ?? [:]
        defaults.removePersistentDomain(forName: Self.settings)
        defaults.set(style.rawValue, forKey: "playerStyle")
        let saved = SavedAccount(id: "ytms-ui-tests", name: "Test Listener")
        defaults.setVolatileDomain(signedIn ? ["accounts": try JSONEncoder().encode([saved])] : [:],
                                   forName: UserDefaults.argumentDomain)
        account = Account()
        // A song is asked for, and goes on loading: nothing is ever heard.
        player = Player(resolve: { _ in
            try await Task.sleep(for: .seconds(3600))
            throw CancellationError()
        })
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let downloads = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        let host = NSHostingView(rootView: RootView().environment(player).environment(account)
            .environment(Downloads(indexURL: downloads))
            .tint(AccentChoice.standard.tint)
            .transaction {
                if !animates { ($0.animation, $0.disablesAnimations) = (nil, true) }
            })
        host.sizingOptions = []   // the window's size is ours
        window.contentView = host
        window.setContentSize(size)
        if signedIn {   // given its cookies here, the account never goes to the Keychain
            await account.use(Identity(account: saved.id), cookies: "SAPISID=test; __Secure-3PAPISID=test")
        } else {
            await ytm.setAuth(nil)
        }
        try await settle()
    }

    private func close() {
        window.close()
        account.library.forget(account: "ytms-ui-tests")
        UserDefaults.standard.setPersistentDomain(savedSettings, forName: Self.settings)
    }

    /// Goes to a page by the dev harness's name for it ("albums", or a playlist's `VL…`), and waits for it.
    func open(_ page: String) async throws {
        try await ask(["page": page])
    }

    /// What the dev harness's `ui` tool does: `upNext`, `nowPlaying`, `query`.
    func ask(_ what: [String: Any]) async throws {
        NotificationCenter.default.post(name: .devUI, object: nil, userInfo: what)
        try await settle()
    }

    func resize(_ size: NSSize) async throws {
        window.setContentSize(size)
        try await settle()
    }

    /// Lays the window out until the app has nothing left to do or to ask for. What freezes ytms on screen (a page that gains and
    /// loses its scroll bar without end, a list that keeps guessing its height) never gets there, and throws.
    /// A song that's playing is paused first: the bars beside it never stop moving.
    func settle() async throws {
        if player.isPlaying { player.togglePlay() }
        let limit = Date.now.addingTimeInterval(10)
        var quiet = 0
        while quiet < 8, Date.now < limit {
            let before = Self.cpuSeconds(), asked = FakeYouTube.asked.count
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(10))
            quiet = Self.cpuSeconds() - before < 0.002 && FakeYouTube.asked.count == asked ? quiet + 1 : 0
        }
        if quiet < 8 { throw NeverSettles(window: window.frame.size, page: page?.documentView?.frame.size ?? .zero) }
    }

    struct NeverSettles: Error { let window: NSSize, page: NSSize }

    /// How long the main thread has worked so far. Waiting, and whatever else the Mac is doing, don't count.
    static func cpuSeconds() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }

    // MARK: Scrolling

    /// Everything that scrolls up and down, the widest first: the page, then Up Next and the sidebar.
    var scrollViews: [NSScrollView] {
        func all(_ view: NSView) -> [NSScrollView] {
            view.subviews.flatMap { [$0 as? NSScrollView].compactMap(\.self) + all($0) }
        }
        return (window.contentView.map(all) ?? []).filter { $0.frame.height > 200 }
            .sorted { $0.frame.width > $1.frame.width }
    }
    var page: NSScrollView? { scrollViews.first }
    var sidebar: NSScrollView? { scrollViews.last }

    /// Scrolls to `part` of the way down, 0 to 1.
    func scroll(_ view: NSScrollView, to part: Double) async throws {
        let hidden = (view.documentView?.frame.height ?? 0) - view.contentView.bounds.height
        let top = -view.contentInsets.top
        view.contentView.scroll(to: NSPoint(x: view.contentView.bounds.minX, y: max(top, hidden * part)))
        view.reflectScrolledClipView(view.contentView)
        try await settle()
    }
}

/// What macOS says about scroll bars: always there and taking room (`legacy`), or over the page (`overlay`). The real
/// setting is read once a process, so its answer is replaced.
@MainActor enum ScrollBars {
    private static var style = NSScroller.Style.legacy
    private static var isReplaced = false

    static func use(_ style: NSScroller.Style) {
        self.style = style
        if !isReplaced, let method = class_getClassMethod(NSScroller.self,
                                                          #selector(getter: NSScroller.preferredScrollerStyle)) {
            isReplaced = true
            let answer: @convention(block) (AnyObject) -> Int = { _ in MainActor.assumeIsolated { Self.style.rawValue } }
            method_setImplementation(method, imp_implementationWithBlock(answer))
        }
        NotificationCenter.default.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }
}

/// Ends the run, saying what it was doing, if `body` isn't done in `seconds`: a test whose own thread is stuck in
/// SwiftUI's layout can't fail, only hang.
@MainActor func unlessStuck<T>(_ what: String, seconds: Double = 20, _ body: () async throws -> T) async rethrows -> T {
    let stuck = DispatchWorkItem {
        FileHandle.standardError.write(Data("✘ ytms froze for \(Int(seconds)) s: \(what)\n".utf8))
        exit(1)
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: stuck)
    defer { stuck.cancel() }
    return try await body()
}
