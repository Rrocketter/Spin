// Spotify and Apple Music polling and control (spec 5). Main thread only.
import AppKit
import Foundation

/// Polls one player app (Spotify by default, Music for Apple Music). The coordinator decides
/// which bridge publishes to the store (`setPublishing`); every bridge keeps its own state.
final class SpotifyBridge {
    // Callbacks into the coordinator.
    /// The app started or stopped answering. Fires on each change and once for the first outcome.
    var onActiveChanged: ((Bool) -> Void)?
    /// The playing / paused / stopped state changed (spec 5.7 decides the source from it).
    var onStatusChanged: (() -> Void)?
    /// The current track id changed (nil = no current track). Only while publishing.
    var onTrackChanged: ((Track?) -> Void)?
    /// Permission flag changes. Without a handler the bridge writes the store itself.
    var onPermissionDeniedChanged: ((Bool) -> Void)?

    let app: PlayerApp
    private let store: NowPlayingStore
    private let runner: SpotifyScriptRunning
    private let isRunning: () -> Bool
    private let now: () -> Date

    private(set) var isActive = false
    /// True once the first outcome (active or not) was reported.
    var hasReported: Bool { reportedActive != nil }
    private var reportedActive: Bool?
    private(set) var started = false

    /// Only a publishing bridge writes the store. Defaults to true (a lone bridge).
    private(set) var isPublishing = true
    private var justDelivered = false
    /// Latest decoded state, kept while not publishing so a switch is instant.
    private(set) var latestSnapshot: PlaybackSnapshot?
    /// When the player last went from not playing to playing. nil while not playing.
    private(set) var playingSince: Date?
    private(set) var denied = false

    private var cachedTrack: Track?
    private var lastTrackID: String?
    private var failures = 0
    private var slowMode = false
    private var notRunning = true
    private var fastRecheckUntil = Date.distantPast

    /// All AppleScript work runs here, never on the main thread (when the runner allows it).
    private let scriptQueue = DispatchQueue(label: "spin.spotify.script", qos: .userInitiated)
    /// Cover reads can be slow (cloud tracks, Music busy). They get their own queue so they
    /// never hold up a poll or a play, pause or skip press.
    private let artworkQueue = DispatchQueue(label: "spin.spotify.artwork", qos: .utility)
    private var inFlight = false

    private var timer: Timer?
    private var quickTimers: [Timer] = []
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    /// Duration in milliseconds of the most recent light polls, for the acceptance check.
    private(set) var lightPollMilliseconds: [Double] = []

    init(
        store: NowPlayingStore,
        app: PlayerApp = .spotify,
        runner: SpotifyScriptRunning? = nil,
        isRunning: (() -> Bool)? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.app = app
        self.runner = runner ?? SpotifyAppleScriptRunner(app: app)
        self.isRunning = isRunning ?? { app.isRunning() }
        self.now = now
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        observe()
        pollNow()
    }

    /// Forget everything read so far, as if the app had never answered (used when the source
    /// setting switches this app off).
    func deactivate() {
        forgetTrack()
        reportedActive = nil
        isActive = false
        isPublishing = false
        latestSnapshot = nil
        playingSince = nil
        notRunning = true
        inFlight = false
        if denied {
            denied = false
            setDenied(false)
        }
    }

    func stop() {
        started = false
        timer?.invalidate()
        timer = nil
        quickTimers.forEach { $0.invalidate() }
        quickTimers.removeAll()
        for entry in observers { entry.center.removeObserver(entry.token) }
        observers.removeAll()
    }

    private func observe() {
        let workspace = NSWorkspace.shared.notificationCenter
        let bundleID = app.bundleID
        let isSpotify: (Notification) -> Bool = { note in
            (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier == bundleID
        }
        let launch = workspace.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, isSpotify(note) else { return }
            self.fastRecheckUntil = self.now().addingTimeInterval(30)
            self.pollNow()
        }
        let terminate = workspace.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, isSpotify(note) else { return }
            self.pollNow()
        }
        observers.append((workspace, launch))
        observers.append((workspace, terminate))

        let distributed = DistributedNotificationCenter.default()
        let changed = distributed.addObserver(
            forName: app.changeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // A trigger only: the poll stays the source of truth (spec 5.4).
            self?.pollSoon(after: 0.1)
        }
        observers.append((distributed, changed))
    }

    // MARK: Scheduling

    /// False while no Spin surface can be seen: the poll slows to 10 s. The
    /// PlaybackStateChanged notification still triggers a poll at once.
    private(set) var isObserved = true

    func setObserved(_ value: Bool) {
        guard value != isObserved else { return }
        isObserved = value
        guard started else { return }
        if value { pollNow() } else { scheduleNext() }
    }

    /// Spotify re-checks every 5 s while closed as a safety net. Music does not: the launch
    /// notification and a short fast re-check after it are enough, so a closed Music costs no wakeups.
    private var pollsWhileClosed: Bool { app == .spotify }

    private var interval: TimeInterval {
        if denied { return 10 }
        if notRunning { return now() < fastRecheckUntil ? 1 : 5 }
        if !isObserved { return 10 }
        return slowMode ? 3 : 1
    }

    private func scheduleNext() {
        timer?.invalidate()
        timer = nil
        guard started else { return }
        if notRunning, !denied, !pollsWhileClosed, now() >= fastRecheckUntil { return }
        let next = Timer(timeInterval: interval, repeats: false) { [weak self] _ in self?.pollNow() }
        next.tolerance = interval / 10
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    func pollSoon(after delay: TimeInterval) {
        guard started else { return }
        quickTimers.removeAll { !$0.isValid }
        let quick = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.pollNow() }
        RunLoop.main.add(quick, forMode: .common)
        quickTimers.append(quick)
    }

    // MARK: Polling

    /// Runs a script off the main thread when the runner allows it; `completion` runs on main.
    private func execute(
        _ script: SpotifyScript,
        on queue: DispatchQueue? = nil,
        completion: @escaping (Result<NSAppleEventDescriptor, SpotifyScriptError>) -> Void
    ) {
        if runner.runsOffMain {
            let runner = runner
            let stillRunning = isRunning
            (queue ?? scriptQueue).async {
                // The app may have quit since the main-thread check. `tell application` would
                // relaunch it, so look again right before the Apple event.
                let result: Result<NSAppleEventDescriptor, SpotifyScriptError> =
                    stillRunning()
                    ? runner.run(script)
                    : .failure(SpotifyScriptError(code: SpotifyScriptError.notRunningCodes.min() ?? -600, message: "not running"))
                DispatchQueue.main.async { completion(result) }
            }
        } else {
            completion(runner.run(script))
        }
    }

    /// One poll tick. Always reschedules the regular timer. Polls never overlap.
    func pollNow() {
        guard isRunning() else {
            notRunning = true
            resetErrorState()
            setActive(false)
            scheduleNext()
            return
        }
        notRunning = false
        guard !inFlight else {
            scheduleNext()
            return
        }
        inFlight = true
        poll()
    }

    private func finishPoll() {
        inFlight = false
        scheduleNext()
    }

    private func poll() {
        // The first poll and any poll without a known track read everything.
        let needsFull = lastTrackID == nil
        let kind: SpotifyScript = needsFull ? .full : .light
        let started = DispatchTime.now()
        execute(kind) { [weak self] result in
            guard let self else { return }
            guard self.started else {
                self.inFlight = false
                return
            }
            let sampledAt = self.now()
            if kind == .light { self.recordLightPoll(since: started) }
            switch result {
            case .failure(let error):
                self.handle(error)
                self.finishPoll()
            case .success(let descriptor):
                self.process(descriptor, kind: kind, sampledAt: sampledAt)
            }
        }
    }

    private func process(_ descriptor: NSAppleEventDescriptor, kind: SpotifyScript, sampledAt: Date) {
        guard let reading = SpotifyParser.parse(descriptor) else {
            handle(SpotifyScriptError(code: -2, message: "unreadable result"))
            finishPoll()
            return
        }
        if kind == .light, !reading.trackID.isEmpty, reading.trackID != cachedTrack?.id {
            // Track changed: one full read (spec 5.2).
            execute(.full) { [weak self] result in
                guard let self else { return }
                guard self.started else {
                    self.inFlight = false
                    return
                }
                switch result {
                case .failure(let error):
                    self.handle(error)
                case .success(let full):
                    if let fullReading = SpotifyParser.parse(full) {
                        self.succeed(reading: fullReading, track: fullReading.track, sampledAt: self.now())
                    } else {
                        self.handle(SpotifyScriptError(code: -2, message: "unreadable result"))
                    }
                }
                self.finishPoll()
            }
            return
        }
        let track = kind == .light && !reading.trackID.isEmpty ? cachedTrack : reading.track
        succeed(reading: reading, track: track, sampledAt: sampledAt)
        finishPoll()
    }

    private func succeed(reading: SpotifyReading, track decoded: Track?, sampledAt: Date) {
        resetErrorState()
        let track = decorated(decoded)
        let changed = lastTrackID != reading.trackID
        lastTrackID = reading.trackID
        cachedTrack = track
        let snapshot = SpotifyParser.snapshot(
            from: reading, track: track, sampledAt: sampledAt, source: app.playbackSource)
        let previous = latestSnapshot
        let statusChanged = previous?.status != snapshot.status || (previous?.track == nil) != (track == nil)
        if snapshot.status == .playing {
            if previous?.status != .playing || playingSince == nil { playingSince = sampledAt }
        } else {
            playingSince = nil
        }
        latestSnapshot = snapshot
        justDelivered = false
        // May make this bridge the publisher (which delivers `latestSnapshot` at once).
        setActive(true)
        if statusChanged { onStatusChanged?() }
        guard isPublishing else { return }
        // An unchanged reading keeps the old snapshot, so a steady poll causes no UI churn.
        if changed || !Self.isSteady(snapshot, comparedTo: store.snapshot) {
            store.update(snapshot)
        }
        if changed && !justDelivered { onTrackChanged?(track) }
    }

    /// Music has no artwork URL. Its cover is looked up by artist and album (spec 6.4).
    private func decorated(_ track: Track?) -> Track? {
        guard app == .appleMusic, var track else { return track }
        track.artworkURL = AppleMusicArtwork.coverURL(artist: track.artist, album: track.album, title: track.title)
        return track
    }

    /// The coordinator picks one publisher. Switching on delivers the kept state and cover.
    func setPublishing(_ value: Bool) {
        guard value != isPublishing else { return }
        isPublishing = value
        guard value, let snapshot = latestSnapshot else { return }
        justDelivered = true
        store.update(snapshot)
        onTrackChanged?(cachedTrack)
    }

    /// Reads the embedded cover of the current track (Music only). `completion` runs on main
    /// with raw image bytes, or nil when there is none, the track moved on, or Music is closed.
    func readEmbeddedArtwork(trackID: String, completion: @escaping (Data?) -> Void) {
        guard app == .appleMusic, isActive, isRunning(), lastTrackID == trackID else {
            completion(nil)
            return
        }
        execute(.artwork, on: artworkQueue) { [weak self] result in
            guard let self, self.lastTrackID == trackID, case .success(let descriptor) = result else {
                completion(nil)
                return
            }
            let data = descriptor.data
            completion(data.isEmpty ? nil : data)
        }
    }

    /// True when `new` matches what `old` already predicts for this moment.
    private static func isSteady(_ new: PlaybackSnapshot, comparedTo old: PlaybackSnapshot) -> Bool {
        guard old.source == new.source, old.status == new.status, old.track?.id == new.track?.id,
            old.track == new.track
        else { return false }
        let predicted = old.position(at: new.sampledAt)
        return abs(predicted - new.position) < 0.3
    }

    private func setDenied(_ value: Bool) {
        if let onPermissionDeniedChanged {
            onPermissionDeniedChanged(value)
        } else {
            store.setPermissionDenied(value)
        }
    }

    private func resetErrorState() {
        failures = 0
        slowMode = false
        if denied {
            denied = false
            setDenied(false)
        }
    }

    private func handle(_ error: SpotifyScriptError) {
        switch error.code {
        case SpotifyScriptError.notPermitted:
            denied = true
            setDenied(true)
            forgetTrack()
            setActive(false)
        case let code where SpotifyScriptError.notRunningCodes.contains(code):
            notRunning = true
            forgetTrack()
            setActive(false)
        case SpotifyScriptError.timeout:
            // Keep the last snapshot and back off (spec 5.6).
            slowMode = true
            if reportedActive == nil { setActive(false) }
        default:
            failures += 1
            if failures >= 5 { slowMode = true }
            if reportedActive == nil { setActive(false) }
        }
    }

    private func forgetTrack() {
        lastTrackID = nil
        cachedTrack = nil
    }

    private func setActive(_ value: Bool) {
        isActive = value
        guard reportedActive != value else { return }
        reportedActive = value
        if !value {
            forgetTrack()
            latestSnapshot = nil
            playingSince = nil
        }
        onActiveChanged?(value)
    }

    private func recordLightPoll(since start: DispatchTime) {
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
        lightPollMilliseconds.append(ms)
        if lightPollMilliseconds.count > 120 { lightPollMilliseconds.removeFirst() }
        #if DEBUG
        if ms > 100 { print("[Spin] Spotify light poll took \(Int(ms)) ms") }
        #endif
    }

    var medianLightPollMilliseconds: Double? {
        guard !lightPollMilliseconds.isEmpty else { return nil }
        let sorted = lightPollMilliseconds.sorted()
        return sorted[sorted.count / 2]
    }

    // MARK: Controls

    /// Sends a transport command. Returns false when Spotify is not the source or not running.
    @discardableResult
    func send(_ command: PlaybackCommand) -> Bool {
        guard isActive, isRunning() else { return false }
        let script: SpotifyScript
        switch command {
        case .playPause: script = .playPause
        case .next: script = .next
        case .previous: script = .previous
        }
        execute(script) { [weak self] result in
            if case .failure(let error) = result { self?.handle(error) }
        }
        pollSoon(after: 0.15)
        pollSoon(after: 0.6)
        return true
    }
}
