// PACKAGE: playback. Pure choice of the active player (spec 5.7).
import Foundation

/// What the selector needs to know about one running, answering player.
struct SourceCandidate: Equatable {
    var status: PlaybackStatus
    var hasTrack: Bool
    /// When it last started playing. nil while not playing.
    var playingSince: Date?
}

enum SourceSelector {
    /// The app that feeds Spin, or nil for the standalone player. A nil candidate is an app
    /// that is closed, denied, switched off or has not answered yet.
    ///
    /// - A forced setting uses that app when it answers, else standalone.
    /// - Auto: the playing app wins. If both play, the one that started playing most recently
    ///   (a tie goes to `lastActive`, then Spotify). If none plays, keep `lastActive` while it
    ///   still answers; else take a paused app with a track, else any answering app; else standalone.
    static func choose(
        setting: MusicSourceSetting,
        spotify: SourceCandidate?,
        appleMusic: SourceCandidate?,
        lastActive: PlayerApp?
    ) -> PlayerApp? {
        switch setting {
        case .spotify: return spotify == nil ? nil : .spotify
        case .appleMusic: return appleMusic == nil ? nil : .appleMusic
        case .auto: break
        }
        var candidates: [(app: PlayerApp, value: SourceCandidate)] = []
        if let spotify { candidates.append((.spotify, spotify)) }
        if let appleMusic { candidates.append((.appleMusic, appleMusic)) }
        guard !candidates.isEmpty else { return nil }

        let playing = candidates.filter { $0.value.status == .playing }
        if playing.count == 1 { return playing[0].app }
        if playing.count > 1 {
            let newest = playing.map { $0.value.playingSince ?? .distantPast }.max() ?? .distantPast
            let tied = playing.filter { ($0.value.playingSince ?? .distantPast) == newest }
            if tied.count == 1 { return tied[0].app }
            return tied.first { $0.app == lastActive }?.app ?? tied[0].app
        }
        if let lastActive, candidates.contains(where: { $0.app == lastActive }) { return lastActive }
        return (candidates.first { $0.value.status == .paused && $0.value.hasTrack } ?? candidates[0]).app
    }
}
