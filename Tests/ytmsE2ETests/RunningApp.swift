import AppKit
import Testing
@testable import TestSupport

/// ytms-e2e.app running, as a person has it: launched through macOS, in the background, and asked over its dev harness
/// what it's doing. It has a home of its own to keep its data in, which a second launch finds again.
@MainActor final class RunningApp {
    static let bundleID = "com.kasvith.ytms.e2e"
    /// What scripts/e2e.sh made for the run: the app's homes and the list of what it launched, all deleted after it.
    nonisolated static let folder = ProcessInfo.processInfo.environment["YTMS_E2E_FOLDER"].map { URL(filePath: $0) }
    private static let harness = URL(string: "http://127.0.0.1:47812/mcp")!

    let home: URL
    private let app: NSRunningApplication
    var pid: pid_t { app.processIdentifier }

    /// Runs `body` with the app open on a new home, its window up; then stops it, however it went.
    static func with(_ server: PretendServer, home: URL? = nil, _ body: (RunningApp) async throws -> Void) async throws {
        let ytms = try await RunningApp(server, home: home)
        let result: Result<Void, any Error>
        do {
            // The harness starts with the window.
            try await waitUntil("its window opens") { (try? await ytms.state()) != nil }
            try await ytms.call("control", ["action": "volume", "level": 0])
            // The harness can answer a moment before macOS has the window.
            try await waitUntil("macOS has its window") { !ytms.windows.isEmpty }
            #expect(ytms.windows.allSatisfy { $0.level < 0 }, "over the person's windows")
            result = .success(try await body(ytms))
        } catch {
            result = .failure(error)
            ytms.sample()
        }
        ytms.app.forceTerminate()
        try await waitUntil("ytms is gone") { ytms.app.isTerminated }
        // It leaves this as it's brought to the front, and quits (Sources/ytms/Dev/E2E.swift).
        #expect(!FileManager.default.fileExists(atPath: ytms.home.path + "/came-to-the-front"), "ytms-e2e came to the front")
        try result.get()
    }

    private init(_ server: PretendServer, home given: URL?) async throws {
        let folder = try #require(Self.folder)
        guard NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty else {
            throw Failure("Another ytms-e2e is running: one at a time, as they share their settings and port.")
        }
        home = given ?? folder.appending(path: UUID().uuidString)
        if given == nil {
            // Settings go by the bundle id, not the home: a new home starts without any.
            UserDefaults.standard.removePersistentDomain(forName: Self.bundleID)
            // What the challenge solver makes of YouTube's player script and keeps (ChallengeSolver), so the app can ask as
            // the account's web player, which says where to report a play.
            let solver = home.appending(path: "Library/Caches/ytms/player")
            try FileManager.default.createDirectory(at: solver, withIntermediateDirectories: true)
            try "20000\n_result.n = _result.sig = (challenge) => challenge"
                .write(to: solver.appending(path: "\(FakeYouTube.playerID).js"), atomically: true, encoding: .utf8)
        }
        let how = NSWorkspace.OpenConfiguration()
        how.activates = false
        how.addsToRecentItems = false
        how.createsNewApplicationInstance = true
        how.environment = ["CFFIXED_USER_HOME": home.path, "YTMS_E2E": "http://127.0.0.1:\(server.port)"]
        // The same on every Mac: English, a window's size, scroll bars that take room (they've frozen pages), no slowing
        // down behind other windows, and no windows brought back by macOS after a crash. Now Playing's artwork stands
        // still: it drifts whether or not a song plays, which would hide anything else that never rests. And nothing of it
        // in the person's menu bar.
        how.arguments = ["-AppleLanguages", "(en)", "-NSWindow Frame main-AppWindow-1", "0 0 1800 1000 0 0 1920 1080 ",
                         "-AppleShowScrollBars", "Always", "-NSAppSleepDisabled", "YES", "-ApplePersistenceIgnoreState", "YES",
                         "-livingArtwork", "NO", "-menuBarExtra", "NO"]
        let bundle = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../dist/ytms-e2e.app").standardized
        app = try await NSWorkspace.shared.openApplication(at: bundle, configuration: how)
        let pids = folder.appending(path: "pids")
        try ((try? String(contentsOf: pids, encoding: .utf8)) ?? "").appending("\(app.processIdentifier)\n")
            .write(to: pids, atomically: true, encoding: .utf8)
    }

    /// What each of its threads is doing, kept with its log for whoever looks into a failure. CI's Macs let only root look.
    private func sample() {
        let file = home.deletingLastPathComponent().appending(path: home.lastPathComponent + ".sample.txt").path
        let look = ["/usr/bin/sample", "\(pid)", "1", "-file", file]
        let onCI = ProcessInfo.processInfo.environment["CI"] != nil
        let sample = Process()
        sample.executableURL = URL(filePath: onCI ? "/usr/bin/sudo" : look[0])
        sample.arguments = onCI ? ["-n"] + look : Array(look.dropFirst())
        sample.standardOutput = FileHandle.nullDevice
        sample.standardError = FileHandle.nullDevice
        if (try? sample.run()) != nil { sample.waitUntilExit() }
    }

    /// Quits it as ⌘Q does, so it saves what it keeps.
    func quit() async throws {
        app.terminate()
        try await waitUntil("ytms quits") { self.app.isTerminated }
    }

    // MARK: Asking it

    struct State: Decodable {
        struct Player: Decodable {
            let index: Int?, isPlaying: Bool, position: Double, duration: Double, volume: Double
            let queue: [String], lastError: String?
        }
        struct Account: Decodable { let signedIn: Bool, playlists: Int, liked: Int?, problem: String? }
        let player: Player, account: Account, events: [String], log: [String]
    }

    /// Calls one of the dev harness's tools; its answer, as JSON or plain words. It answers on the main thread, so an app
    /// that's stuck doesn't.
    @discardableResult func call(_ tool: String, _ arguments: [String: Any] = [:]) async throws -> Data {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { throw Failure("ytms-e2e is in front") }
        var request = URLRequest(url: Self.harness, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": tool, "arguments": arguments]])
        struct Reply: Decodable {
            struct Result: Decodable { let content: [Content], isError: Bool? }
            struct Content: Decodable { let text: String }
            let result: Result
        }
        let reply = try JSONDecoder().decode(Reply.self, from: try await URLSession.shared.data(for: request).0).result
        let text = reply.content.first?.text ?? ""
        if reply.isError == true { throw Failure("\(tool): \(text)") }
        return Data(text.utf8)
    }

    func state() async throws -> State { try JSONDecoder().decode(State.self, from: try await call("app_state")) }

    /// Its state once it's as `condition` wants it.
    @discardableResult
    func wait(for what: String, seconds: Double = 20, _ condition: (State) -> Bool) async throws -> State {
        var state = try await state()
        func now() -> String { (["\(state.player)", "\(state.account)"] + state.log.suffix(15)).joined(separator: "\n") }
        try await waitUntil(what, seconds: seconds, saying: now) {
            state = try await self.state()
            return condition(state)
        }
        return state
    }

    private struct Answer: Decodable { let mainThreadSeconds: Double }

    /// Shows `page`, then for a moment asks for one answer after another: the longest its main thread worked before it gave
    /// one, in seconds. By the main thread's own clock, so what else a busy Mac does isn't counted. No answer for 2 seconds
    /// is a page that froze, whatever the reason: the app's log says in what (HangWatch).
    func stall(opening page: String) async throws -> Double {
        func worked(_ what: [String: Any] = [:]) async throws -> Double {
            try JSONDecoder().decode(Answer.self, from: try await call("ui", what)).mainThreadSeconds
        }
        var last = try await worked(["page": page]), longest = 0.0
        let start = ContinuousClock.now
        while ContinuousClock.now - start < .seconds(0.4) {
            let asked = ContinuousClock.now
            let now = try await worked()
            #expect(ContinuousClock.now - asked < .seconds(2), "\(page) froze ytms")
            (longest, last) = (max(longest, now - last), now)
        }
        return longest
    }

    /// Each page's usual `stall`: the median of `rounds`, the pages taking turns.
    func stalls(opening pages: [String], rounds: Int) async throws -> [String: Double] {
        var all: [String: [Double]] = [:]
        for page in Array(repeating: pages, count: rounds).joined() {
            let stall = try await stall(opening: page)
            all[page, default: []].append(stall)
        }
        return all.mapValues { $0.sorted()[$0.count / 2] }
    }

    // MARK: From outside

    /// The share of one core it uses for `seconds`, 1 being all of it.
    func cpu(over seconds: Double) async throws -> Double {
        let before = cpuSeconds(), start = ContinuousClock.now
        try await Task.sleep(for: .seconds(seconds))
        return (cpuSeconds() - before) / ((ContinuousClock.now - start) / .seconds(1))
    }

    private func cpuSeconds() -> Double {
        var usage = rusage_info_v0(), clock = mach_timebase_info()
        mach_timebase_info(&clock)
        _ = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V0, $0) }
        }
        return Double(usage.ri_user_time + usage.ri_system_time) * Double(clock.numer) / Double(clock.denom) / 1e9
    }

    /// Its windows on screen as macOS lists them; a level below 0 is behind every ordinary window.
    var windows: [(frame: CGRect, level: Int)] {
        // In every Space: with an app in full screen, the person is in another than the window opens in.
        let all = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return all.filter { $0[kCGWindowOwnerPID] as? pid_t == pid }.compactMap { window in
            guard let bounds = window[kCGWindowBounds] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds),
                  let level = window[kCGWindowLayer] as? Int,
                  frame.width >= 600, frame.height >= 400 else { return nil }   // not what AppKit keeps out of sight
            return (frame, level)
        }
    }

    /// The files it has open.
    func openFiles() throws -> [String] {
        let lsof = Process(), output = Pipe()
        lsof.executableURL = URL(filePath: "/usr/sbin/lsof")
        lsof.arguments = ["-p", "\(pid)", "-Fn"]
        lsof.standardOutput = output
        try lsof.run()
        let text = String(bytes: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return text.split(separator: "\n").filter { $0.hasPrefix("n/") }.map { String($0.dropFirst()) }
    }
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Looks every 50 ms until it's so, and fails if it isn't in `seconds`.
@MainActor func waitUntil(_ what: String, seconds: Double = 30, saying state: () -> String = { "" },
                          _ condition: () async throws -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(seconds)
    while try await !condition() {
        guard ContinuousClock.now < deadline else { throw Failure("Not in \(Int(seconds)) s: \(what)\n\(state())") }
        try await Task.sleep(for: .milliseconds(50))
    }
}
