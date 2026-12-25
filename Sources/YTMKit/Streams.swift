import Foundation

/// Stream resolution, as ytm-rs does it: anonymously, as the visionOS client (its plain itag 140
/// file, or its HLS manifest where googlevideo cuts files off at 1 MiB), then iOS Producer for
/// "Made for Kids" songs. The account's own music.youtube.com player (its `n`/`sig` challenges
/// solved by `ChallengeSolver`) only for what those refuse (Premium-only, age-restricted, a region
/// block): it streams with no PO token, which a browser always has, so it's asked as little as can be.
/// To play (`opus`), the anonymous clients' Opus (itag 251, ~130 kbps) where the song has it: the same
/// bitrate as AAC's 140, but better sounding. Downloads keep to AAC, saved as .m4a.
extension YTMClient {
    /// googlevideo refuses visionOS file bytes past this offset on networks in a PO-token
    /// experiment (Nov 2026); HLS segments still play there.
    static let cutOffOffset: Int64 = 1 << 20

    /// When a song is refused ("Premium only") and asking for it another way then fails, the refusal is thrown, as it
    /// says more; `toKeep`, for a download, the failure is: it may pass, while a refused song is given up for good.
    func resolveStream(videoID: String, opus: Bool = false, toKeep: Bool = false) async throws -> ResolvedStream {
        do {
            return try await anonymousStream(videoID, opus: opus, toKeep: toKeep)
        } catch let refusal {
            do {
                if let stream = try await accountStream(videoID) { return stream }
            } catch let error where toKeep || error as? YTMError == .signedOut {
                throw error
            } catch {}
            throw refusal
        }
    }

    /// The account's web player's stream, or nil where it has none to give: not Premium (known,
    /// or found out by a cut-off file), or refused. Throws what may pass.
    private func accountStream(_ videoID: String) async throws -> ResolvedStream? {
        guard auth != nil, isPremium != false else { return nil }
        if cutOff[ClientProfile.webRemix.name] != true {
            do {
                let account = accounts, stream = try await webStream(videoID: videoID)
                let end = (stream.contentLength ?? 0) - 1024
                if await !isCutOff(stream, client: .webRemix, at: end, for: account) { return stream }
            } catch let error as YTMError where error.isFinal {
                return nil
            }
        }
        if isPremium == true { throw DownloadError.fileRefused }   // a member's file does come, another time
        return nil
    }

    /// The app clients' stream. Where their files are cut off, it's asked for once more under a new visitor ID: some
    /// IDs are refused every file and others none, on one network (Dec 2026). If that's cut off too, HLS plays.
    private func anonymousStream(_ videoID: String, opus: Bool, toKeep: Bool) async throws -> ResolvedStream {
        let visitorData = await anonymousVisitorData()
        let stream = try await askAppClients(videoID, opus: opus, toKeep: toKeep, visitorData: visitorData)
        guard stream.isHLS, !stream.isLive else { return stream }
        if isCurrent(visitorData) {
            guard !renewedVisitor, areFilesCutOff else { return stream }
            fileRefused()
        }   // else another song's refusal has replaced it meanwhile
        return (try? await anonymousStream(videoID, opus: opus, toKeep: toKeep)) ?? stream
    }

    /// Whether the app clients still ask with this visitor ID: not once `fileRefused` or another account replaced it.
    /// Nil, for the account's own client, is.
    private func isCurrent(_ visitorData: String?) -> Bool {
        visitorData == nil || visitorData == (auth == nil ? web : anonymousWeb)?.visitorData
    }

    private var areFilesCutOff: Bool {
        [ClientProfile.visionOS, .iosProducer].contains { cutOff[$0.name] == true }
    }

    /// visionOS, then iOS Producer for what visionOS calls unplayable, with no account's visitor ID.
    private func askAppClients(_ videoID: String, opus: Bool, toKeep: Bool,
                               visitorData: String) async throws -> ResolvedStream {
        do {
            let player = try await player(videoID, as: .visionOS, visitorData: visitorData)
            return try await stream(from: player, client: .visionOS, opus: opus, visitorData: visitorData)
        } catch YTMError.unplayable(let reason) {
            // visionOS answers a "Made for Kids" song as it does a missing one; iOS Producer
            // plays the former. Otherwise the first answer stands.
            do {
                let player = try await player(videoID, as: .iosProducer, visitorData: visitorData)
                return try await stream(from: player, client: .iosProducer, opus: opus, visitorData: visitorData)
            } catch let error where toKeep && (error as? YTMError)?.isFinal != true {
                throw error
            } catch {
                throw YTMError.unplayable(reason)
            }
        }
    }

    /// `/player` on www.youtube.com as an app client, refusals thrown as typed errors.
    func player(_ videoID: String, as profile: ClientProfile, visitorData: String) async throws -> JSON {
        var client = profile.device
        client["clientName"] = .string(profile.name)
        client["clientVersion"] = .string(profile.version)
        client["userAgent"] = .string(profile.userAgent)
        // English whatever the app's language: refusal reasons are matched as English text.
        client["hl"] = "en"
        client["gl"] = .string(context.gl)
        if !visitorData.isEmpty { client["visitorData"] = .string(visitorData) }
        let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false")!
        var request = Self.jsonRequest(url, [
            "context": ["client": .object(client)],
            "videoId": .string(videoID),
            "contentCheckOk": true,
            "racyCheckOk": true,
        ])
        request.setValue(profile.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(String(profile.id), forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(profile.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        if !visitorData.isEmpty { request.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        request.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        let response = try await send(request)
        if let error = Self.playabilityError(response["playabilityStatus"]) {
            // Taken for a bot's, the ID isn't kept: the next launch asks with another. A private video's answer is a
            // `loginRequired` too, so by its words, which `hl` has in English; any it doesn't know leave the ID alone.
            if case .loginRequired(let reason) = error, reason.contains("not a bot"), isCurrent(visitorData) {
                forgetVisitor()
            }
            throw error
        }
        return response
    }

    /// The account's path: `/player` as music.youtube.com's web client, signed, with the player
    /// version's STS; itag 140, with its challenges solved. Anonymous or without Premium,
    /// googlevideo refuses these files past ~1 MiB (no PO token), which `isCutOff` at the file's
    /// end catches.
    func webStream(videoID: String) async throws -> ResolvedStream {
        let player = try await webPlayer(videoID)
        // Live: its itag 140 is the live edge, not a file, and googlevideo refuses (403) this client's
        // HLS without the web player's token. The app clients' HLS plays: on to them.
        if Self.isLive(player) { throw YTMError.noAudioStream }
        guard let format = Self.audioFormat(player, itag: 140),
              let link = ChallengedURL(format: format) else { throw YTMError.noAudioStream }
        let answers = try await solver.solve(n: link.n.map { [$0] } ?? [], sig: link.sig.map { [$0] } ?? [])
        guard let url = link.solved(answers) else { throw ChallengeSolver.failure("unanswered challenge") }
        var stream = Self.fileStream(format, url: url, player: player)
        stream.tracking = Self.tracking(player)
        return stream
    }

    /// The web client's `/player`. Without the player version's STS it answers "The page
    /// needs to be reloaded".
    func webPlayer(_ videoID: String) async throws -> JSON {
        let sts = try await solver.signatureTimestamp()
        let player = try await call("player", [
            "videoId": .string(videoID),
            "playbackContext": ["contentPlaybackContext": [
                "html5Preference": "HTML5_PREF_WANTS", "signatureTimestamp": .number(Double(sts)),
            ]],
            "contentCheckOk": true,
            "racyCheckOk": true,
        ])
        if let error = Self.playabilityError(player["playabilityStatus"]) { throw error }
        return player
    }

    /// The file (Opus, if asked for and there is one), unless it's cut off here and there's HLS to play
    /// instead; always HLS when live (a live stream's itag 140 is its live edge, which AVPlayer can't play
    /// as a file). The cut-off is probed on the file that would play: a refused Opus file's AAC can pass.
    func stream(from player: JSON, client: ClientProfile, opus: Bool = false,
                visitorData: String? = nil) async throws -> ResolvedStream {
        let hls = Self.hlsStream(player)
        if Self.isLive(player) {
            guard var hls else { throw YTMError.noAudioStream }
            hls.isLive = true
            return hls
        }
        let opusFile = opus ? await opusStream(player) : nil
        guard var file = opusFile ?? Self.fileStream(player) else {
            guard let hls else { throw YTMError.noAudioStream }
            return hls
        }
        file.visitorData = visitorData
        if let hls, await isCutOff(file, client: client) { return hls }
        return file
    }

    /// itag 251 with its playlist, read from the WebM file's header and index (its first few hundred
    /// bytes); nil where the song has no Opus or its header won't read, and AAC plays.
    func opusStream(_ player: JSON) async -> ResolvedStream? {
        guard let f = Self.audioFormat(player, itag: 251), let url = URL(string: f["url"].string ?? ""),
              let length = f["contentLength"].string.flatMap({ Int64($0) }),
              let index = Self.byteRange(f["indexRange"]),
              let head = try? await bytes(of: url, 0...index.upperBound, timeout: 10),
              let remux = OpusRemux.head(head, fileLength: length) else { return nil }
        var stream = Self.fileStream(f, url: url, player: player)
        stream.opus = remux
        stream.segments = remux.segments
        stream.playlist = Self.opusPlaylist(remux.segments)
        return stream
    }

    /// Whether googlevideo refuses this client's file bytes past 1 MiB on this network: one
    /// ranged GET at `offset`, just past the mark by default (403 there means cut off).
    /// The answer is about the visitor ID the file was asked for with, and only kept while that's the one in use: songs
    /// load side by side, and one's refusal can come after another's has had the ID replaced.
    /// An account's own file has none: its answer is about `account`, the one it was asked for with (`accounts`).
    /// ponytail: probed once per client and visitor ID; per song if networks flip mid-run.
    func isCutOff(_ file: ResolvedStream, client: ClientProfile, at offset: Int64 = cutOffOffset,
                  for account: Int? = nil) async -> Bool {
        guard let length = file.contentLength, length > Self.cutOffOffset else { return false }
        func isCurrent() -> Bool { account ?? accounts == accounts && self.isCurrent(file.visitorData) }
        if let known = cutOff[client.name], isCurrent() { return known }
        var request = URLRequest(url: file.url, timeoutInterval: 10)
        request.httpShouldHandleCookies = false
        request.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("bytes=\(offset)-\(offset + 1023)", forHTTPHeaderField: "Range")
        // Offline or odd answers: no verdict, and the file is tried.
        guard let (_, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode,
              status == 403 || (200..<300).contains(status) else { return false }
        if isCurrent() {
            cutOff[client.name] = status == 403
            // The next launch asks anew.
            if status == 403, client.name != ClientProfile.webRemix.name { forgetVisitor() }
        }
        return status == 403
    }

    /// googlevideo refused an app client's file partway (`opusFragment` threw `YTMError.http`). Seen Dec 2026: a
    /// run's visitor ID held to each file's first ~1 MiB while new ones got every byte, which `isCutOff`'s probe
    /// (then of the AAC file only) let through. The first time, the anonymous visitor ID goes, so the next stream
    /// is asked for, and probed, under a new one; after that, these clients' files count as cut off and their HLS
    /// plays, for the rest of the run. Not for a `file` of the old ID, such as a next song loaded before it went: that
    /// one only has to be asked for again.
    /// ponytail: one new visitor ID per run; any later refusal means HLS until relaunch.
    public func fileRefused(_ file: ResolvedStream? = nil) {
        guard isCurrent(file?.visitorData) else { return }
        forgetVisitor()
        if renewedVisitor {
            for client in [ClientProfile.visionOS, .iosProducer] { cutOff[client.name] = true }
        } else {
            renewedVisitor = true
            anonymousWeb = nil
            if auth == nil { web = nil }   // signed out, they ask with webConfig's visitor ID
            for client in [ClientProfile.visionOS, .iosProducer] { cutOff[client.name] = nil }   // probed again
        }
    }

    // MARK: Reading the player response

    /// itag 140 (AAC-LC 128 kbps in MP4) with a plain URL.
    static func fileStream(_ player: JSON) -> ResolvedStream? {
        guard let f = audioFormat(player, itag: 140), let url = URL(string: f["url"].string ?? "") else { return nil }
        return fileStream(f, url: url, player: player)
    }

    /// An itag's format. A dubbed video lists each itag once per language: the original
    /// track, else the default one.
    static func audioFormat(_ player: JSON, itag: Int) -> JSON? {
        let formats = player["streamingData"]["adaptiveFormats"].array.filter { $0["itag"].int == itag }
        return formats.first(where: isOriginalTrack)
            ?? formats.first(where: { $0["audioTrack"]["audioIsDefault"].bool == true }) ?? formats.first
    }

    static func fileStream(_ f: JSON, url: URL, player: JSON) -> ResolvedStream {
        ResolvedStream(
            url: url, isHLS: false, mimeType: f["mimeType"].string ?? "audio/mp4",
            bitrate: f["averageBitrate"].int ?? f["bitrate"].int,
            contentLength: f["contentLength"].string.flatMap { Int64($0) },
            duration: f["approxDurationMs"].double.map { $0 / 1000 } ?? player["videoDetails"]["lengthSeconds"].double,
            loudnessDb: f["loudnessDb"].double ?? trackLoudness(player),
            expiresAt: expiry(url), hlsURL: hlsURL(player),
            initRange: byteRange(f["initRange"]), indexRange: byteRange(f["indexRange"])
        )
    }

    static func byteRange(_ range: JSON) -> ClosedRange<Int64>? {
        guard let start = range["start"].string.flatMap({ Int64($0) }),
              let end = range["end"].string.flatMap({ Int64($0) }), start <= end else { return nil }
        return start...end
    }

    static func hlsStream(_ player: JSON) -> ResolvedStream? {
        guard let url = hlsURL(player) else { return nil }
        return ResolvedStream(
            url: url, isHLS: true, mimeType: "application/vnd.apple.mpegurl", bitrate: nil, contentLength: nil,
            duration: player["videoDetails"]["lengthSeconds"].double, loudnessDb: trackLoudness(player),
            expiresAt: expiry(url), hlsURL: url
        )
    }

    /// On air now: a 24/7 radio or a live set ("isLive"; a finished one plays as a file).
    static func isLive(_ player: JSON) -> Bool {
        player["videoDetails"]["isLive"].bool == true
    }

    static func hlsURL(_ player: JSON) -> URL? {
        player["streamingData"]["hlsManifestUrl"].string.flatMap(URL.init(string:))
    }

    /// `xtags` is URL-safe base64 of a protobuf holding `acont=original` on a video's original
    /// audio track (`acont=dubbed` on its dubs).
    static func isOriginalTrack(_ format: JSON) -> Bool {
        guard var b64 = format["xtags"].string?.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/") else { return false }
        b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
        return Data(base64Encoded: b64).map { $0.range(of: Data("original".utf8)) != nil } ?? false
    }

    /// The track's loudness above YouTube's target, from `playerConfig.audioConfig`.
    static func trackLoudness(_ player: JSON) -> Double? {
        let config = player["playerConfig"]["audioConfig"]
        if let db = config["loudnessDb"].double { return db }
        guard let track = config["trackAbsoluteLoudnessLkfs"].double ?? config["perceptualLoudnessDb"].double
        else { return nil }
        return track - (config["loudnessTargetLkfs"].double ?? -14)
    }

    /// googlevideo URLs carry their expiry as `expire=<unix s>` (files) or as the path
    /// segment after `expire` (HLS manifests).
    static func expiry(_ url: URL) -> Date? {
        let path = url.pathComponents
        let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "expire" }?.value
            ?? path.firstIndex(of: "expire").flatMap { path.dropFirst($0 + 1).first }
        return raw.flatMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:))
    }

    /// `playabilityStatus` → a typed refusal; nil when it plays. Reasons come in English
    /// (the player is always asked with `hl=en`).
    static func playabilityError(_ status: JSON) -> YTMError? {
        let code = status["status"].string ?? "UNPLAYABLE"
        guard code != "OK" else { return nil }
        let reason = status["reason"].string
            ?? Pages.text(status["errorScreen"]["playerErrorMessageRenderer"]["reason"]) ?? code
        let lower = reason.lowercased()
        if code.hasPrefix("AGE_") || ["your age", "age-restricted", "inappropriate"].contains(where: lower.contains) {
            return .ageRestricted(reason)
        }
        if lower.contains("premium") { return .premiumOnly(reason) }
        if code == "LOGIN_REQUIRED" { return .loginRequired(reason) }
        return .unplayable(reason)
    }
}
