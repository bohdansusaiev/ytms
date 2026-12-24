#if DEBUG
import AppKit
import os
import SwiftUI
import YTMKit

/// ytms-e2e, the debug build the end-to-end tests launch (Tests/ytmsE2ETests, `package.sh --e2e`). It keeps apart from
/// the ytms and ytms-dev on the same Mac: its data is in a home the tests give it (`CFFIXED_USER_HOME`), it leaves the
/// Keychain and the media keys alone, and every request goes to the tests' pretend YouTube Music (`YTMS_E2E`, its
/// address), under the address it was for (`X-URL`). And it never comes to the front, where it would take what the
/// person is typing: to macOS it's a background app (package.sh), its window behind everything (`E2EWindow`).
final class E2E: URLProtocol, @unchecked Sendable {
    static let isOn = Bundle.main.bundleIdentifier == "com.kasvith.ytms.e2e"
    /// The pretend account's session, in place of one from the Keychain.
    static let cookies = "SAPISID=e2e; __Secure-3PAPISID=e2e"
    private static let server = ProcessInfo.processInfo.environment["YTMS_E2E"].flatMap(URL.init(string:))
    private static let session = URLSession(configuration: .ephemeral)
    private var sending: URLSessionDataTask?
    nonisolated(unsafe) private static var awake: (any NSObjectProtocol)?   // set once, as the app starts
    /// Requests with no answer yet, and since when.
    private static let open = OSAllocatedUnfairLock<[ObjectIdentifier: (url: String, since: Date)]>(initialState: [:])

    /// Before the app opens any of its files. Opened by hand it would have this Mac's real ones, so it doesn't open.
    static func start() {
        guard isOn else { return }
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) }
        guard server != nil, let home, NSHomeDirectory() != home else {
            FileHandle.standardError.write(Data("ytms-e2e only runs from scripts/e2e.sh.\n".utf8))
            exit(1)
        }
        URLProtocol.registerClass(E2E.self)
        YouTubeConnection.pretend = [E2E.self]
        // If it's brought to the front all the same it goes at once, and leaves word for the tests (RunningApp.with).
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                               queue: nil) { _ in
            FileManager.default.createFile(atPath: NSHomeDirectory() + "/came-to-the-front", contents: nil)
            exit(1)
        }
        stayAwake()
    }

    /// macOS holds back the timers of an app that nobody sees or hears (App Nap).
    private static func stayAwake() {
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical],
                                                      reason: "End-to-end tests")
        // What stands still goes in the log. By the run loop: Swift's own tasks may be what does.
        let woke = OSAllocatedUnfairLock(initialState: true)
        let timer = Timer(timeInterval: 4, repeats: true) { _ in
            MainActor.assumeIsolated {
                if !woke.withLock({ $0 }) { devLog("stuck: a task's sleep of 0.1 s isn't over after 4 s") }
                for (url, since) in open.withLock({ Array($0.values) }) where since.timeIntervalSinceNow < -4 {
                    devLog("stuck: no answer in \(Int(-since.timeIntervalSinceNow)) s from \(url)")
                }
                woke.withLock { $0 = false }
                Task.detached {
                    try? await Task.sleep(for: .milliseconds(100))
                    woke.withLock { $0 = true }
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    override static func canInit(with request: URLRequest) -> Bool { request.url?.host() != "127.0.0.1" }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {
        Self.open.withLock { $0[ObjectIdentifier(self)] = nil }
        sending?.cancel()
    }

    override func startLoading() {
        guard let url = request.url, let server = Self.server else { return }
        var request = request
        request.url = server
        request.setValue(url.absoluteString, forHTTPHeaderField: "X-URL")
        request.httpBody = body
        Self.open.withLock { $0[ObjectIdentifier(self)] = (url.absoluteString, .now) }
        sending = Self.session.dataTask(with: request) { [self] data, response, error in
            guard let data, let response = response as? HTTPURLResponse,
                  let answer = HTTPURLResponse(url: url, statusCode: response.statusCode, httpVersion: nil,
                                               headerFields: response.allHeaderFields as? [String: String]) else {
                client?.urlProtocol(self, didFailWithError: error ?? URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
        sending?.resume()
    }

    /// A URLProtocol gets a request's body as a stream.
    private var body: Data? {
        guard let stream = request.httpBodyStream else { return request.httpBody }
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while case let read = stream.read(&buffer, maxLength: buffer.count), read > 0 { data += buffer[..<read] }
        return data
    }
}

/// Keeps the window it's in right above the desktop, so behind every other, and lets clicks through. A background app's
/// window opens in front of the others too, and the person's next click would be on it.
struct E2EWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Keeper() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Keeper: NSView {
        /// Before the window is shown.
        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            window?.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            window?.ignoresMouseEvents = true
        }
    }
}
#endif
