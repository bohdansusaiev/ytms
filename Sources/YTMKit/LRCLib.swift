import Foundation

/// LRCLib (lrclib.net), the open lyrics database: synced lyrics for songs YouTube Music has none
/// timed for, and words for songs it has none at all. No key, no account.
extension YTMClient {
    /// LRCLib asks clients to name themselves; nothing about the listener goes with it.
    static let lrclibAgent = "ytms (https://ytms.kasvith.me)"

    /// `GET /api/get`: the best match for the song, by its title, artist, album and length (LRCLib
    /// matches the length to ±2 s). Nil when it has no such song, or it's instrumental.
    func lrclibLyrics(title: String, artist: String, album: String?, duration: TimeInterval?) async throws -> Lyrics? {
        var url = URLComponents(string: "https://lrclib.net/api/get")!
        var query = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if let album { query.append(URLQueryItem(name: "album_name", value: album)) }
        if let duration { query.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        url.queryItems = query
        // A literal `+` would arrive as a space.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: url.url!, timeoutInterval: 15)
        request.httpShouldHandleCookies = false
        request.setValue(Self.lrclibAgent, forHTTPHeaderField: "User-Agent")
        do {
            return Pages.lrclib(try await send(request))
        } catch YTMError.http(404, _) {
            return nil
        }
    }
}

extension Pages {
    /// An LRCLib record: `syncedLyrics` (LRC) when it has them, else `plainLyrics`; both null when
    /// it's `instrumental`.
    static func lrclib(_ v: JSON) -> Lyrics? {
        let synced = lrc(v["syncedLyrics"].string ?? "")
        if !synced.isEmpty { return Lyrics(lines: synced, source: "LRCLib") }
        guard let plain = v["plainLyrics"].string, !plain.isEmpty else { return nil }
        let lines = plain.trimmingCharacters(in: .newlines).components(separatedBy: "\n")
        return Lyrics(lines: lines.map { Lyrics.Line(text: $0, start: nil) }, source: "LRCLib")
    }

    /// LRC: `[mm:ss.xx]` (or `.xxx`) before each line's words, several when a line repeats.
    /// Tags that aren't times (`[ar:…]`, `[offset:…]`) and untimed lines are skipped.
    static func lrc(_ text: String) -> [Lyrics.Line] {
        var lines: [Lyrics.Line] = []
        for row in text.split(whereSeparator: \.isNewline) {
            var rest = row[...]
            var starts: [TimeInterval] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]"),
                  let start = lrcTime(rest[rest.index(after: rest.startIndex)..<close]) {
                starts.append(start)
                rest = rest[rest.index(after: close)...]
            }
            let words = rest.trimmingCharacters(in: .whitespaces)
            lines += starts.map { Lyrics.Line(text: words, start: $0) }
        }
        return lines.sorted { ($0.start ?? 0) < ($1.start ?? 0) }
    }

    /// `mm:ss.xx` in seconds.
    private static func lrcTime(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) else { return nil }
        let time = minutes * 60 + seconds
        return (0..<1e6).contains(time) ? time : nil   // Double reads "nan" and "inf" too
    }
}
