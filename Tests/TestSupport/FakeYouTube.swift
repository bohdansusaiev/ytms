import AppKit
import Foundation
import os

/// YouTube Music, as far as these tests need it: it answers every request the app makes in this process, out of a
/// library the test made up. Nothing reaches the network, and a request it has no answer for gets a 404.
final class FakeYouTube: URLProtocol, @unchecked Sendable {
    struct Song { var id: String, title: String, artist: String, album: String, length: String }
    struct Card { var id: String, title: String, subtitle: String }

    /// What the account has. Made up by each test, small or large.
    struct Library: Sendable {
        var playlists: [Card] = []
        var songs: [Song] = []
        var liked: [Song] = []
        var albums: [Card] = []
        var artists: [Card] = []
        /// Cards and rows on each page of a list.
        var pageSize = 100
    }

    private struct State: Sendable {
        var library = Library()
        var asked: [String] = []
        var unanswered: [String] = []
    }
    private static let state = OSAllocatedUnfairLock(initialState: State())

    static var library: Library {
        get { state.withLock { $0.library } }
        set { state.withLock { $0 = State(library: newValue) } }
    }
    /// What the app has asked for since the library was set: "browse FEmusic_liked_playlists".
    static var asked: [String] { state.withLock { $0.asked } }
    static var unanswered: [String] { state.withLock { $0.unanswered } }

    // MARK: URLProtocol

    override static func canInit(with request: URLRequest) -> Bool { request.url?.host != "127.0.0.1" }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let (status, type, data) = Self.answer(url, body: request.sentBody)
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
        let body = (try? JSONSerialization.jsonObject(with: sent)) as? [String: Any] ?? [:]
        let endpoint = url.path.replacingOccurrences(of: "/youtubei/v1/", with: "")
        let what = (body["browseId"] ?? body["continuation"] ?? body["query"] ?? body["input"]
            ?? (body["target"] as? [String: Any])?["videoId"]) as? String
        let name = [endpoint, what].compactMap(\.self).joined(separator: " ")
        let library = state.withLock { state in
            state.asked.append(name)
            return state.library
        }
        guard let page = page(endpoint, what ?? "", library),
              let data = try? JSONSerialization.data(withJSONObject: page) else {
            state.withLock { $0.unanswered.append(name) }
            return (404, "application/json", Data("{}".utf8))
        }
        return (200, "application/json", data)
    }

    /// One grey square for every cover.
    private static let cover: Data = {
        let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
                                       samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let grey = NSColor(deviceRed: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        for x in 0..<8 { for y in 0..<8 { picture.setColor(grey, atX: x, y: y) } }
        return picture.representation(using: .png, properties: [:])!
    }()
}

// MARK: - Its answers

extension FakeYouTube {
    private typealias Object = [String: Any]

    private static func page(_ endpoint: String, _ what: String, _ library: Library) -> Object? {
        switch endpoint {
        case "account/account_menu":
            return ["activeAccountHeaderRenderer": ["accountName": text("Test Listener"),
                                                    "channelHandle": text("@listener")]]
        case "account/accounts_list", "/RotateCookies", "like/like", "like/removelike", "like/dislike": return [:]
        case "browse": return browse(what, library)
        case "search": return recorded("search")
        case "music/get_search_suggestions": return recorded("search_suggestions")
        default: return nil
        }
    }

    private static func browse(_ what: String, _ library: Library) -> Object? {
        // A continuation is the list's own name and where to go on from: "FEmusic_liked_albums#100".
        let parts = what.split(separator: "#")
        let start = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        let id = String(parts.first ?? "")
        let end = { (count: Int) in min(count, start + library.pageSize) }
        func slice<T>(_ list: [T]) -> ArraySlice<T> { list[min(start, list.count)..<end(list.count)] }
        func next(_ count: Int) -> Object {
            end(count) < count ? ["continuations": [["nextContinuationData": ["continuation": "\(id)#\(end(count))"]]]] : [:]
        }
        func grid(_ cards: [Card], _ type: String) -> Object {
            let shelf = ["items": slice(cards).map { card($0, type) }].merging(next(cards.count)) { $1 }
            return start > 0 ? ["continuationContents": ["gridContinuation": shelf]] : single(["gridRenderer": shelf])
        }
        func rows(_ rows: [Object], of count: Int, _ wrap: (Object) -> Object, _ more: String) -> Object {
            let shelf = (["contents": rows] as Object).merging(next(count)) { $1 }
            return start > 0 ? ["continuationContents": [more: shelf]] : wrap(shelf)
        }
        switch id {
        case "FEwhat_to_watch": return [:]
        case "FEmusic_home": return recorded("home")
        case "FEmusic_explore": return recorded("explore")
        case "FEmusic_history": return recorded("history")
        case "FEmusic_liked_playlists": return grid(library.playlists, "PLAYLIST")
        case "FEmusic_liked_albums": return grid(library.albums, "ALBUM")
        case "FEmusic_library_corpus_track_artists", "FEmusic_library_corpus_artists":
            return rows(slice(library.artists).map(artist), of: library.artists.count,
                        { single(["musicShelfRenderer": $0]) }, "musicShelfContinuation")
        case "FEmusic_liked_videos":
            return rows(slice(library.songs).map(song), of: library.songs.count,
                        { single(["musicShelfRenderer": $0]) }, "musicShelfContinuation")
        case "VLLM":
            return rows(slice(library.liked).map(song), of: library.liked.count, {
                ["contents": ["twoColumnBrowseResultsRenderer": ["secondaryContents": [
                    "sectionListRenderer": ["contents": [["musicPlaylistShelfRenderer": $0]]]]]]]
            }, "musicPlaylistShelfContinuation")
        case _ where id.hasPrefix("VL"): return recorded("playlist_page")
        case _ where id.hasPrefix("MPREb_"): return recorded("album")
        case _ where id.hasPrefix("UC"): return recorded("artist")
        default: return nil
        }
    }

    /// A real answer, from YTMKitTests' fixtures.
    private static func recorded(_ name: String) -> Object? {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../YTMKitTests/Fixtures/\(name).json")
        return (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? Object
    }

    private static func single(_ block: Object) -> Object {
        ["contents": ["singleColumnBrowseResultsRenderer": ["tabs": [["tabRenderer": ["content": [
            "sectionListRenderer": ["contents": [block],
                                    "header": ["musicSideAlignedItemRenderer": ["endItems": [[
                                        "musicSortFilterButtonRenderer": sortButton]]]]]]]]]]]]
    }

    private static var sortButton: Object {
        ["title": text("Recently saved"), "menu": ["musicMultiSelectMenuRenderer": ["options": []]]]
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
        ["musicResponsiveListItemRenderer": [
            "flexColumns": [column(text(song.title)), column(text(song.artist)), column(text(song.album))],
            "fixedColumns": [["musicResponsiveListItemFixedColumnRenderer": ["text": text(song.length)]]],
            "playlistItemData": ["videoId": song.id], "thumbnail": picture(song.id)] as Object]
    }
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
