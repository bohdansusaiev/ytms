import AppKit
import Foundation
import os

/// YouTube Music, as far as these tests need it: it answers every request the app makes in this process, out of a
/// library the test made up. Nothing reaches the network, and a request it has no answer for gets a 404.
final class FakeYouTube: URLProtocol, @unchecked Sendable {
    struct Song { var id: String, title: String, artist: String, album: String, length: String, links = false }
    struct Card { var id: String, title: String, subtitle: String }

    /// What the account has. Made up by each test, small or large.
    struct Library: Sendable {
        var playlists: [Card] = []
        var songs: [Song] = []
        var liked: [Song] = []
        var albums: [Card] = []
        var artists: [Card] = []
        /// More shelves at Home's end: songs, albums and videos in turn.
        var moreHome = 0
        /// Cards and rows on each page of a list.
        var pageSize = 100
    }

    private struct State: Sendable {
        var library = Library()
        var asked: [String] = []
        var unanswered: [String] = []
        var held: String?
        var waiting: [@Sendable () -> Void] = []
    }
    private static let state = OSAllocatedUnfairLock(initialState: State())

    static var library: Library {
        get { state.withLock { $0.library } }
        set { state.withLock { $0 = State(library: newValue) } }
    }
    /// What the app has asked for since the library was set: "browse FEmusic_liked_playlists".
    static var asked: [String] { state.withLock { $0.asked } }
    /// Keeps the answer to that request back ("browse VLOWN") until it's nil again.
    static func hold(_ request: String?) {
        let waiting = state.withLock { state in
            defer { state.waiting = [] }
            state.held = request
            return state.waiting
        }
        waiting.forEach { $0() }
    }
    static var unanswered: [String] { state.withLock { $0.unanswered } }

    // MARK: URLProtocol

    override static func canInit(with request: URLRequest) -> Bool { request.url?.host != "127.0.0.1" }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let sent = request.sentBody
        let (status, type, data) = Self.answer(url, body: sent)
        let isHeld = Self.state.withLock { state in
            guard let held = state.held, state.asked.last == held else { return false }
            state.waiting.append { self.send(url, status, type, data) }
            return true
        }
        if !isHeld { send(url, status, type, data) }
    }

    private func send(_ url: URL, _ status: Int, _ type: String, _ data: Data) {
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": type])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// Status, content type and body for a request, whoever asks: this protocol, or a server of the E2E tests'.
    static func answer(_ url: URL, body sent: Data) -> (status: Int, type: String, body: Data) {
        if ["googleusercontent.com", "ytimg.com", "ggpht.com"].contains(where: { url.host?.hasSuffix($0) == true }) { return (200, "image/png", cover) }
        if url.path.isEmpty || url.path == "/" {
            return (200, "text/html", Data(#"{"VISITOR_DATA":"tests","INNERTUBE_CLIENT_VERSION":"1.0"}"#.utf8))
        }
        if url.path == "/videoplayback" { return (200, "audio/webm", audio) }
        if url.path == "/iframe_api" { return (200, "text/javascript", Data("'/s/player/\(playerID)/'".utf8)) }
        let body = (try? JSONSerialization.jsonObject(with: sent)) as? [String: Any] ?? [:]
        let endpoint = url.path.replacingOccurrences(of: "/youtubei/v1/", with: "")
        let what = (body["browseId"] ?? body["continuation"] ?? body["query"] ?? body["input"] ?? body["videoId"]
            ?? (body["target"] as? [String: Any])?["videoId"]) as? String ?? url.song
        let name = [endpoint, what].compactMap(\.self).joined(separator: " ")
        let library = state.withLock { state in
            state.asked.append(name)
            return state.library
        }
        guard let page = page(endpoint, what ?? "", body["params"] as? String, library),
              let data = try? JSONSerialization.data(withJSONObject: page) else {
            state.withLock { $0.unanswered.append(name) }
            return (404, "application/json", Data("{}".utf8))
        }
        return (200, "application/json", data)
    }

    /// The web player's version, for the app's challenge solver. There's no script for it: the solver fails and the song
    /// isn't reported to History, unless a test has put the solver's own cached answer on disk.
    static let playerID = "0e2e0e2e"

    /// A minute of silence for every song, as YouTube has them: Opus in WebM, ten seconds to a cluster.
    private static let audio = fixture("opus_silence.webm") ?? Data()

    /// One grey square for every cover.
    private static let cover: Data = {
        let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
                                       samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        memset(picture.bitmapData!, 0x80, picture.bytesPerPlane)
        return picture.representation(using: .png, properties: [:])!
    }()
}

// MARK: - Its answers

extension FakeYouTube {
    private typealias Object = [String: Any]

    private static func page(_ endpoint: String, _ what: String, _ params: String?, _ library: Library) -> Object? {
        switch endpoint {
        case "account/account_menu":
            return ["activeAccountHeaderRenderer": ["accountName": text("Test Listener"),
                                                    "channelHandle": text("@listener")]]
        case "account/accounts_list", "/RotateCookies", "like/like", "like/removelike", "like/dislike": return [:]
        case "browse": return browse(what, library)
        case "search":
            // By the filter's `params` (SearchFilter).
            let filter = ["EgWKAQII": "search_songs", "EgWKAQIQ": "search_videos"][params.map { String($0.prefix(8)) } ?? ""]
            return recorded(filter ?? "search")
        case "player": return player(what)
        case "next": return recorded("radio")
        case "/api/stats/playback", "/api/stats/watchtime": return [:]
        case "music/get_search_suggestions": return recorded("search_suggestions")
        default: return nil
        }
    }

    private static func browse(_ what: String, _ library: Library) -> Object? {
        // A continuation is the list's own name and where to go on from: "FEmusic_liked_albums#100".
        let parts = what.split(separator: "#")
        let start = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        let name = String(parts.first ?? ""), id = name.replacing("~", with: "")
        var library = library
        if name.hasSuffix("~") {   // the order picked under Sort by
            library.albums.reverse()
            library.artists.reverse()
        }
        let end = { (count: Int) in min(count, start + library.pageSize) }
        func slice<T>(_ list: [T]) -> ArraySlice<T> { list[min(start, list.count)..<end(list.count)] }
        func next(_ count: Int) -> Object {
            end(count) < count ? ["continuations": [["nextContinuationData": ["continuation": "\(name)#\(end(count))"]]]] : [:]
        }
        func grid(_ cards: [Card], _ type: String) -> Object {
            let shelf = ["items": slice(cards).map { card($0, type) }].merging(next(cards.count)) { $1 }
            return start > 0 ? ["continuationContents": ["gridContinuation": shelf]] : single(["gridRenderer": shelf], name)
        }
        func rows(_ rows: [Object], of count: Int, _ wrap: (Object) -> Object, _ more: String) -> Object {
            let shelf = (["contents": rows] as Object).merging(next(count)) { $1 }
            return start > 0 ? ["continuationContents": [more: shelf]] : wrap(shelf)
        }
        switch id {
        case "FEwhat_to_watch": return [:]
        case "FEmusic_home": return home(library.moreHome)
        case "FEmusic_explore": return recorded("explore")
        case "FEmusic_history": return recorded("history")
        case "FEmusic_liked_playlists": return grid(library.playlists, "PLAYLIST")
        case "FEmusic_liked_albums": return grid(library.albums, "ALBUM")
        case "FEmusic_library_corpus_track_artists", "FEmusic_library_corpus_artists":
            return rows(slice(library.artists).map(artist), of: library.artists.count,
                        { single(["musicShelfRenderer": $0], name) }, "musicShelfContinuation")
        case "FEmusic_liked_videos":
            return rows(slice(library.songs).map(song), of: library.songs.count,
                        { single(["musicShelfRenderer": $0], name) }, "musicShelfContinuation")
        case "VLLM":
            return rows(slice(library.liked).map(song), of: library.liked.count, {
                ["contents": ["twoColumnBrowseResultsRenderer": ["secondaryContents": [
                    "sectionListRenderer": ["contents": [["musicPlaylistShelfRenderer": $0]]]]]]]
            }, "musicPlaylistShelfContinuation")
        case "VLOWN": return recorded("own_playlist")
        case _ where id.hasPrefix("VL"): return recorded("playlist_page")
        case _ where id.hasPrefix("MPREb_"): return recorded("album")
        case _ where id.hasPrefix("UC"): return recorded("artist")
        default: return nil
        }
    }

    /// The recorded Home, and as many shelves more.
    private static func home(_ more: Int) -> Object? {
        guard more > 0, var page = recorded("home"), var contents = page["contents"] as? Object,
              var column = contents["singleColumnBrowseResultsRenderer"] as? Object,
              var tab = (column["tabs"] as? [Object])?.first?["tabRenderer"] as? Object,
              var content = tab["content"] as? Object, var list = content["sectionListRenderer"] as? Object,
              let shelves = list["contents"] as? [Object] else { return recorded("home") }
        list["continuations"] = nil
        list["contents"] = shelves + (0..<more).map { n in
            let items = (0..<(n % 3 == 0 ? 12 : 10)).map { i -> Object in
                switch n % 3 {
                case 0: song(Song(id: "home\(n)-\(i)", title: "Song \(i)", artist: "Artist \(i)", album: "Album \(i)",
                                  length: "3:21", links: true))
                case 1: card(Card(id: "MPREb_\(n)_\(i)", title: "Album \(i)", subtitle: "Album • Artist \(i)"), "ALBUM")
                default: video("video\(n)-\(i)", "Video \(i)")
                }
            }
            return ["musicCarouselShelfRenderer": ["header": ["musicCarouselShelfBasicHeaderRenderer": [
                "title": text("Shelf \(n)")]], "contents": items]]
        }
        content["sectionListRenderer"] = list
        tab["content"] = content
        column["tabs"] = [["tabRenderer": tab]]
        contents["singleColumnBrowseResultsRenderer"] = column
        page["contents"] = contents
        return page
    }

    private static func video(_ id: String, _ title: String) -> Object {
        ["musicTwoRowItemRenderer": [
            "title": text(title), "subtitle": text("Artist • 1M views"), "thumbnailRenderer": picture(id),
            "navigationEndpoint": ["watchEndpoint": ["videoId": id, "watchEndpointMusicSupportedConfigs": [
                "watchEndpointMusicConfig": ["musicVideoType": "MUSIC_VIDEO_TYPE_OMV"]]]]] as Object]
    }

    /// A real answer, from YTMKitTests' fixtures.
    private static func recorded(_ name: String) -> Object? {
        fixture("\(name).json").flatMap { try? JSONSerialization.jsonObject(with: $0) } as? Object
    }

    private static func fixture(_ name: String) -> Data? {
        try? Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../YTMKitTests/Fixtures/\(name)"))
    }

    /// Any song plays, whichever client asks: `audio`, and where to report that it did.
    private static func player(_ id: String) -> Object {
        let index = audio.firstRange(of: Data([0x1F, 0x43, 0xB6, 0x75]))?.lowerBound ?? 1   // up to the first cluster
        let opus: Object = ["itag": 251, "mimeType": "audio/webm; codecs=\"opus\"", "bitrate": 130_000,
                            "url": "https://tests.googlevideo.com/videoplayback?itag=251&docid=\(id)",
                            "contentLength": "\(audio.count)", "approxDurationMs": "60000",
                            "indexRange": ["start": "0", "end": "\(index - 1)"]]
        func stats(_ name: String) -> Object { ["baseUrl": "https://music.youtube.com/api/stats/\(name)?docid=\(id)"] }
        return ["playabilityStatus": ["status": "OK"], "videoDetails": ["videoId": id, "lengthSeconds": "60"],
                "streamingData": ["adaptiveFormats": [opus]],
                "playbackTracking": ["videostatsPlaybackUrl": stats("playback"),
                                     "videostatsWatchtimeUrl": stats("watchtime")]]
    }

    private static func single(_ block: Object, _ name: String) -> Object {
        ["contents": ["singleColumnBrowseResultsRenderer": ["tabs": [["tabRenderer": ["content": [
            "sectionListRenderer": ["contents": [block],
                                    "header": ["musicSideAlignedItemRenderer": ["endItems": [[
                                        "musicSortFilterButtonRenderer": sortButton(name)]]]]]]]]]]]]
    }

    private static func sortButton(_ name: String) -> Object {
        let id = name.replacing("~", with: "")
        func option(_ title: String, _ token: String) -> Object {
            ["musicMultiSelectMenuItemRenderer": ["title": text(title), "selectedCommand": ["commandExecutorCommand": [
                "commands": [["browseSectionListReloadEndpoint": ["continuation": [
                    "reloadContinuationData": ["continuation": token]]]]]]]]]
        }
        return ["title": text(name == id ? "Recently saved" : "Z to A"), "menu": ["musicMultiSelectMenuRenderer": [
            "options": [option("Recently saved", id), option("Z to A", id + "~")]]]]
    }

    private static func text(_ string: String) -> Object { ["runs": [["text": string]]] }

    private static func picture(_ id: String) -> Object {
        ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [
            ["url": "https://lh3.googleusercontent.com/\(id)=w226-h226", "width": 226, "height": 226]]]]]
    }

    private static func opens(_ id: String, _ type: String) -> Object {
        ["browseEndpoint": ["browseId": id, "browseEndpointContextSupportedConfigs": [
            "browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_" + type]]]]
    }

    private static func card(_ card: Card, _ type: String) -> Object {
        ["musicTwoRowItemRenderer": ["title": text(card.title), "subtitle": text(card.subtitle),
                                     "navigationEndpoint": opens(card.id, type),
                                     "thumbnailRenderer": picture(card.id)] as Object]
    }

    private static func column(_ text: Object) -> Object { ["musicResponsiveListItemFlexColumnRenderer": ["text": text]] }

    private static func artist(_ artist: Card) -> Object {
        ["musicResponsiveListItemRenderer": ["flexColumns": [column(text(artist.title)), column(text(artist.subtitle))],
                                             "navigationEndpoint": opens(artist.id, "ARTIST"),
                                             "thumbnail": picture(artist.id)] as Object]
    }

    private static func song(_ song: Song) -> Object {
        func name(_ name: String, _ id: String, _ type: String) -> Object {
            song.links ? ["runs": [["text": name, "navigationEndpoint": opens(id + name, type)]]] : text(name)
        }
        return ["musicResponsiveListItemRenderer": [
            "flexColumns": [column(text(song.title)), column(name(song.artist, "UC", "ARTIST")),
                            column(name(song.album, "MPREb_", "ALBUM"))],
            "fixedColumns": [["musicResponsiveListItemFixedColumnRenderer": ["text": text(song.length)]]],
            "playlistItemData": ["videoId": song.id], "thumbnail": picture(song.id)] as Object]
    }
}

private extension URL {
    /// The song a stats URL is about.
    var song: String? { URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "docid" }?.value }
}

private extension URLRequest {
    /// A URLProtocol gets a request's body as a stream.
    var sentBody: Data {
        guard let stream = httpBodyStream else { return httpBody ?? Data() }
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while case let read = stream.read(&buffer, maxLength: buffer.count), read > 0 { data.append(contentsOf: buffer[..<read]) }
        return data
    }
}
