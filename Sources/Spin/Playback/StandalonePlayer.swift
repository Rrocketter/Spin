// PACKAGE: playback. Built-in record player used when Spotify is not the source (spec 7.1).
import Foundation

/// A small state machine over `BuiltInArtwork` records. Main thread only.
/// Time comes from an injected clock, so tests can drive it.
final class StandalonePlayer {
    private(set) var index = 0
    private(set) var status: PlaybackStatus = .playing
    private(set) var isFrozen = true

    private var position: TimeInterval = 0
    private var sampledAt: Date

    private let now: () -> Date
    private let recordCount: Int
    private let trackProvider: (Int) -> Track
    private let publish: (PlaybackSnapshot) -> Void
    private let showRecord: (Int) -> Void
    private var timer: Timer?
    private let runsTimer: Bool

    init(
        recordCount: Int = BuiltInArtwork.count,
        trackProvider: @escaping (Int) -> Track = BuiltInArtwork.track,
        now: @escaping () -> Date = Date.init,
        runsTimer: Bool = true,
        publish: @escaping (PlaybackSnapshot) -> Void,
        showRecord: @escaping (Int) -> Void
    ) {
        self.recordCount = max(1, recordCount)
        self.trackProvider = trackProvider
        self.now = now
        self.runsTimer = runsTimer
        self.publish = publish
        self.showRecord = showRecord
        self.sampledAt = now()
    }

    var track: Track { trackProvider(index) }

    /// Current position in seconds.
    func currentPosition() -> TimeInterval { snapshot().position(at: now()) }

    func snapshot() -> PlaybackSnapshot {
        PlaybackSnapshot(
            source: .standalone, status: status, track: track, position: position, sampledAt: sampledAt)
    }

    /// Take over (first start, or Spotify quit): continue from the kept position.
    func resume() {
        guard isFrozen else { return }
        isFrozen = false
        sampledAt = now()
        showRecord(index)
        publishNow()
        startTimer()
    }

    /// Spotify took over: keep the position, stop publishing.
    func freeze() {
        guard !isFrozen else { return }
        position = currentPosition()
        sampledAt = now()
        isFrozen = true
        timer?.invalidate()
        timer = nil
    }

    func perform(_ command: PlaybackCommand) {
        guard !isFrozen else { return }
        switch command {
        case .playPause:
            fold()
            status = status == .playing ? .paused : .playing
        case .next:
            go(to: index + 1)
        case .previous:
            if currentPosition() < 3 {
                go(to: index - 1)
            } else {
                position = 0
                sampledAt = now()
            }
        }
        publishNow()
    }

    /// Called once per second: advances at the end of a record and publishes.
    func tick() {
        guard !isFrozen else { return }
        let duration = track.duration
        if status == .playing, duration > 0, snapshot().position(at: now()) >= duration {
            go(to: index + 1)
        }
        publishNow()
    }

    private func fold() {
        position = currentPosition()
        sampledAt = now()
    }

    private func go(to newIndex: Int) {
        index = ((newIndex % recordCount) + recordCount) % recordCount
        position = 0
        sampledAt = now()
        showRecord(index)
    }

    private func publishNow() { publish(snapshot()) }

    private func startTimer() {
        guard runsTimer, timer == nil else { return }
        let next = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }
}
