import Foundation

/// Where a visitor ID of no account's, and the client version read with it, are kept between launches, so the first
/// request and the first song don't wait for music.youtube.com's page. An account's own visitor ID is never kept.
public struct VisitorStore: Sendable {
    let load: @Sendable () -> Data?
    let save: @Sendable (Data?) -> Void

    public init(load: @escaping @Sendable () -> Data?, save: @escaping @Sendable (Data?) -> Void) {
        self.load = load
        self.save = save
    }
}

extension YTMClient {
    /// The one kept, unless it's a day old.
    func savedVisitor() -> WebConfig? {
        let saved = visitors?.load().flatMap { try? JSONDecoder().decode(WebConfig.self, from: $0) }
        return saved.flatMap { $0.isFresh ? $0 : nil }
    }

    /// Keeps `web`, read as no one; not what's made do with when the page can't be read.
    func saveVisitor(_ web: WebConfig) {
        guard !web.visitorData.isEmpty else { return }
        visitors?.save(try? JSONEncoder().encode(web))
    }

    func forgetVisitor() { visitors?.save(nil) }
}
