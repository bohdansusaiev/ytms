import AVFoundation

extension Player {
    /// The crossfade settings in force. An AirPlay route carries one player at a time (it can't mix
    /// two), so while a deck plays over AirPlay, songs change with a cut: a fade would silence one
    /// of its two songs. The saved settings are left as they are. Nor any fade while crossfade isn't offered.
    var fadeSettings: CrossfadeSettings {
        guard !offersCrossfade || decks.contains(where: \.isExternalPlaybackActive) else { return settings }
        var settings = settings
        settings.enabled = false
        return settings
    }
}
