extension YTMClient {
    /// What YouTube's public watch metadata said about a video's like count. The WEB response can supply
    /// metadata even when it declines to return playable streams.
    public enum LikeLookup: Sendable, Equatable {
        /// A count, when the video shares it.
        case count(Int)
        /// The video is there, but its like count isn't public: likes hidden, or the field never sent.
        /// Never worth asking again.
        case unavailable
        /// The request itself failed (no connection, a rate limit, a refused answer): worth retrying.
        case failed
    }

    /// Public YouTube watch metadata for this upload, told apart from a failed request: the count when the
    /// video shares it, `.unavailable` when it doesn't, and a throw only when the request itself failed.
    public func videoLikeLookup(_ videoID: String) async throws -> LikeLookup {
        let response = try await call("player", ["videoId": .string(videoID)], as: .web)
        return Self.likeLookup(in: response, videoID)
    }

    /// The answer's like count, apart: a count, `.unavailable` when the video is there but doesn't share one.
    static func likeLookup(in response: JSON, _ videoID: String) -> LikeLookup {
        guard let answered = response["videoDetails"]["videoId"].string else {
            // Gone or private is an answer; "sign in to confirm you're not a bot" isn't.
            return response["playabilityStatus"]["status"].string == "ERROR" ? .unavailable : .failed
        }
        guard answered == videoID else { return .unavailable }
        let value = response["microformat"]["playerMicroformatRenderer"]["likeCount"]
        guard let number = value.double, let count = Int(exactly: number), count >= 0 else { return .unavailable }
        return .count(count)
    }
}
