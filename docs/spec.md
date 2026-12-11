# Spin: design specification

Status: builder-ready. The shared skeleton described here already exists and compiles.
Every section number is stable; package briefs refer to them.

## 1. Intent

Spin is a free, personal macOS app that puts a live 3D turntable on the desktop. It
shows whatever the Spotify desktop app or the Music app (Apple Music) is playing: the album cover sits on a sleeve
next to the turntable and on the record's label, the record turns while music plays,
and the covers you played before pile up beside it. It needs no login and no network
service of its own. When neither app is the source, Spin plays its own built-in records so
the scene is never empty.

The name, the visuals and the code are original. Nothing in the app, its art or its
documentation may reference or imitate another product's branding.

Constraints that apply to every package:

- macOS 14 or later, Apple Silicon only.
- Swift Package Manager executable, Swift 5 language mode, system frameworks only.
  No third-party dependencies, no paid services.
- No asset files. Every model, texture, cover, icon and environment map is generated
  in code. The only things fetched at run time are the cover image whose URL Spotify
  itself reports and, for Apple Music tracks with no embedded cover, one lookup in the
  free iTunes Search API (§6.4).

## 2. Features and acceptance criteria

Each row names the package that owns the feature and the Core interface it goes
through. Packages are defined in §14.

| # | Feature | Owner | Core interface | Accepted when |
|---|---------|-------|----------------|---------------|
| F1 | Three live scenes: Listening Room, After Hours, Turntable | listening-room, after-hours, turntable | `SpinScene`, `SceneRegistry`, `SceneKind` | Each scene class builds in code, renders through the snapshot tool (§4.5) and in the app, and looks clearly different from the other two. |
| F2 | Wide, Mid, Close framing for the two rooms | listening-room, after-hours (camera), app-shell (menu) | `SceneInput.framing`, `AppSettings.framing` | Changing the framing moves the camera smoothly (about 0.8 s). The Turntable scene ignores framing. |
| F3 | Real-time 3D, as photoreal as procedural geometry and PBR allow | all scene packages | `PBR`, `TextureKit`, §8.1 rules | Physically based materials everywhere, image-based lighting, soft shadows, 60 fps on an M-series Mac at 2560x1600. |
| F4 | Spotify only, no login, read through AppleScript | playback | `NowPlayingStore.update`, `PlaybackSnapshot` | With Spotify playing, the store shows the right track within 1.5 s of a change. Spin never launches Spotify. |
| F5 | Live album art on the sleeve and the record label | playback (image), turntable (surfaces) | `NowPlayingStore.showArtwork`, `SceneInput.artwork` | A track from a new album changes both surfaces within 2 s on a normal connection, with no flash of a blank texture. |
| F6 | Recently played covers stacked beside the turntable | playback (history), turntable (stack) | `NowPlayingStore.recents`, `SceneInput.recents` | After three album changes, the three previous covers are on the stack, newest on top. The stack survives a relaunch. |
| F7 | Track name, artist, live progress bar | overlay | `NowPlayingStore.snapshot`, `PlaybackSnapshot.position(at:)` | The bar moves continuously between polls and matches Spotify's own position within 1 s. |
| F8 | Record stops when paused; optional hide artwork while paused | turntable, Core rule | `SceneInput.isSpinning`, `SceneInput.make` | Pausing stops the platter and returns the tonearm. With the setting on, the sleeve and label go plain while paused. |
| F9 | Hover controls: play/pause, next, previous | overlay (buttons), app-shell (hover tracking), playback (execution) | `InteractionState`, `NowPlayingStore.perform` | Moving the pointer over the window shows the controls even when another app is frontmost; the first click acts. |
| F10 | Transparent mode with a size choice | turntable (scene), app-shell (window) | `SceneInput.transparent`, `AppSettings.transparent`, `DisplaySize` | The rig floats over the wallpaper with real alpha and no backdrop, in three sizes. |
| F11 | Menu bar app; closing the window keeps it running | app-shell | `AppSettings`, `AppEnvironment` | No Dock icon. Every setting is reachable from the menu bar icon. Closing the window does not quit. |
| F12 | Launch at login | app-shell | none (`SMAppService.mainApp`) | The toggle registers and unregisters the bundled app and reflects the real system status. |
| F13 | Works standalone with built-in artwork | playback (player), bundle-art (covers) | `BuiltInArtwork`, `PlaybackSource.standalone` | With Spotify closed, the app shows a built-in record, spins, shows a progress bar and accepts the controls. Spotify stays closed. |
| F15 | Wallpaper by default, Display picker | app-shell | `DisplayMode`, `AppSettings.displayMode` | A new or existing install starts in wallpaper mode (once, §13). The menu's Display submenu picks Wallpaper, Window or Floating. |
| F16 | Live overlay on the lock screen | app-shell | `LockScreenCoordinator`, `LockScreenOverlay`, `LockScreenPolicy`, `LockScreenHoles` | While the screen is locked, the full screen live scene shows above the lock screen, with clear holes for other lock screen content and follows the music (§9.7). |
| F14 | Low Power Mode pauses the two rooms | app-shell, Core rule | `PowerMonitor`, `RenderPolicy`, `AppEnvironment.isRenderingPaused` | In Low Power Mode the rooms stop rendering continuously; the Turntable scene keeps running at 30 fps. |

## 3. Architecture

### 3.1 One module, seven owners

Everything is one SwiftPM executable target, `Spin`. Code is split by directory, and
each directory has exactly one owner (§14). Shared types live in `Sources/Spin/Core`
and in `Sources/Spin/main.swift`, which only the architect edits.

```
Spotify.app ──AppleScript──▶ PlaybackCoordinator ──▶ NowPlayingStore ◀── overlay, menu
                              (playback package)          │
 built-in records ───────────▶        ▲                   │   AppSettings   PowerMonitor
 (bundle-art package)                 │ perform(command)  │        │             │
                                      │                   ▼        ▼             ▼
                              hover controls      AppEnvironment.sceneInput()  isRenderingPaused
                              (overlay package)                 │
                                                                ▼
                                             app-shell scene host ──▶ SpinScene.apply(input)
                                                                         │
                                                         TurntableRig.apply(input)
```

### 3.2 Core types (already written)

| File | Contents |
|------|----------|
| `main.swift` | Entry point. Runs the snapshot tool if asked, otherwise `SpinApp.main()`. `SpinApp` must not be marked `@main`. |
| `Core/Models.swift` | `PlaybackStatus`, `PlaybackSource`, `Track`, `PlaybackSnapshot` (with `position(at:)` and `progress(at:)`), `Cover`, `PlaybackCommand`, `PlaybackCommandHandler`. |
| `Core/Settings.swift` | `SceneKind`, `Framing`, `DisplaySize`, `SettingsKey`, `AppSettings` (persisted, with `effectiveScene`, `effectiveFraming`, `select(scene:)`). |
| `Core/NowPlayingStore.swift` | The single source of truth for playback: `snapshot`, `artwork`, `recents`, `permissionDenied`, and `perform(_:)`. |
| `Core/SceneContract.swift` | `SceneInput` and `SceneInput.make`, the `SpinScene` protocol, `SceneRegistry`, `RigMetrics`. |
| `Core/AppEnvironment.swift` | `PowerMonitor`, `InteractionState`, `RenderPolicy`, and `AppEnvironment` (owns all shared objects, `start()`, `changes`, `sceneInput()`, `isRenderingPaused`). |
| `Core/PBR.swift` | `PBR.material(...)`, the one way to make a physically based material. |
| `Core/TextureKit.swift` | `SeededRandom`, `Field` (tileable noise and wood grain), `TextureKit` (colour ramps, grayscale and normal maps, environment maps, a Core Graphics drawing helper). |
| `Core/SnapshotTool.swift` | Headless renderer (§4.5). |

### 3.3 Rules that hold everywhere

1. **Main thread only.** All Core objects, the store, settings and scenes are used on
   the main thread. Core carries no actor annotations; mutators assert the main queue.
   Background work (downloads, image decoding) hops back to main before touching them.
2. **One writer per thing.** Only the playback package writes to `NowPlayingStore`.
   Only `AppSettings` writes the settings keys. Only the app shell writes
   `InteractionState`.
3. **App rules live in Core.** Whether the record spins, whether art is hidden, which
   scene and framing are effective, and when rendering pauses are all decided by
   `SceneInput.make`, `AppSettings` and `RenderPolicy`. Scenes and views read the
   result. They do not re-derive it.
4. **Glue has a named owner.** Store to scene updates: app-shell (§9.6), using
   `AppEnvironment.changes` and `sceneInput()`. Settings to window: app-shell.
   Low Power to render pause: app-shell, using `isRenderingPaused`. Overlay to
   controls to Spotify: overlay calls `store.perform`, playback executes. Built-in
   artwork: bundle-art draws, playback decides when to use it.

## 4. Build system

### 4.1 Package

`Package.swift` uses `swift-tools-version:5.10`, which keeps the package in Swift 5
language mode under the installed Swift 6.0 compiler, so strict concurrency checking
is off. Platform is `.macOS(.v14)`. There is one executable target, `Spin`, at
`Sources/Spin`, and one test target, `SpinTests`. There are no resources, so
`Bundle.module` is never used.

Commands: `swift build`, `swift test`, `swift run Spin` (unbundled, for development),
`swift build -c release --arch arm64` (what the bundle script uses).

### 4.2 Toolchain and API ceiling

The machine has Xcode 16.0, Swift 6.0 and the macOS 15.0 SDK. Use only APIs available
in macOS 14. Anything introduced in macOS 15 needs an `if #available(macOS 15, *)`
guard and a fallback. APIs newer than the 15.0 SDK do not exist for this build.

### 4.3 `scripts/bundle.sh`

Run from anywhere; it changes to the repository root itself. Steps:

1. `swift build -c release --arch arm64`.
2. Assemble `build/Spin.app/Contents/{MacOS,Resources}` by creating directories and
   overwriting files in place. The file set is fixed, so the script never needs a
   recursive delete and must not use one.
3. Copy the release binary to `Contents/MacOS/Spin`.
4. Write `Contents/Info.plist` with at least:

   | Key | Value |
   |-----|-------|
   | `CFBundleIdentifier` | `com.local.spin` |
   | `CFBundleName`, `CFBundleDisplayName`, `CFBundleExecutable` | `Spin` |
   | `CFBundlePackageType` | `APPL` |
   | `CFBundleShortVersionString` / `CFBundleVersion` | `1.0.0` / `1` |
   | `LSMinimumSystemVersion` | `14.0` |
   | `LSUIElement` | `true` |
   | `NSHighResolutionCapable` | `true` |
   | `NSPrincipalClass` | `NSApplication` |
   | `NSAppleEventsUsageDescription` | "Spin reads the current track from Spotify and sends play, pause, next and previous." |
   | `LSApplicationCategoryType` | `public.app-category.music` |
   | `CFBundleIconFile` | `AppIcon` (only when the icon was built) |

5. Icon (optional): run `scripts/make-icon.swift` to render an original icon with Core
   Graphics, turn it into `AppIcon.icns` with `iconutil`, and copy it to `Resources`.
   If any icon step fails, print a warning and continue without an icon.
6. Sign: `codesign --force --sign "${SPIN_SIGN_IDENTITY:--}" build/Spin.app`. The
   default identity `-` is an ad-hoc signature. Do not enable the hardened runtime and
   do not add entitlements.
7. Verify with `plutil -lint` and `codesign --verify --strict`, then print the path.

Optional flags: `--run` opens the app after building; `--install` copies it to
`~/Applications` with `ditto`.

### 4.4 Signing and permissions

- The first Apple event to Spotify makes macOS ask "Spin wants to control Spotify".
  The usage string in the Info.plist is required for that prompt to appear.
- An ad-hoc signature identifies the app by its code hash. Expect macOS to ask for the
  Automation permission again after each rebuild. `tccutil reset AppleEvents
  com.local.spin` clears stale grants. To keep the grant across rebuilds, create a
  self-signed code-signing certificate in Keychain Access and export its name in
  `SPIN_SIGN_IDENTITY`. The README explains both.
- When run unbundled from a terminal (`swift run Spin`), macOS attributes the Apple
  events to the terminal app, so the prompt names the terminal.
- Launch at login only works from the bundled app (§10.3).

### 4.5 Snapshot tool

`Core/SnapshotTool.swift` renders any scene to a PNG without opening a window. Scene
builders use it to look at their work, and it is the acceptance check for alpha in
transparent mode.

```
swift run Spin --snapshot <listeningRoom|afterHours|turntable>
    [--framing wide|mid|close] [--transparent] [--paused] [--hide-art]
    [--progress 0...1] [--recents 0...5] [--size WxH] [--out path]
```

Defaults: Mid framing, playing, progress 0.35, four recents, 1440x900, output in
`./snapshots/` (git-ignored). It builds the scene through `SceneRegistry`, feeds it
built-in covers, calls `apply(input, animated: false)` and renders one frame at 4x
MSAA. It also prints how long the scene took to build. Use a release build
(`swift run -c release Spin ...`) when judging build time.

Motion can be checked too:

```
    [--time seconds] [--from-paused | --from-playing] [--from-framing wide|mid|close]
```

With `--time T` the tool first applies a "before" state without animation (the
requested state, changed by the `--from-...` flags), then applies the requested state
with `animated: true`, advances the scene clock by T seconds in 1/30 s steps, and
saves that frame. `--paused --from-playing --time 0.8` shows the tonearm on its way
back; `--framing close --from-framing wide --time 0.4` shows the camera mid-move; a
large T must give the same picture as the unanimated snapshot.

This was tested: `SCNAction` motion follows the renderer's clock exactly, and implicit
`SCNTransaction` animation does not move at all under it. That is the reason for the
rule in §8.1 that all motion uses `SCNAction`.

### 4.6 Tests

`Tests/SpinTests/CoreTests.swift` covers the Core rules. A package may add test files
under its own test folder (§14). Tests are optional for packages; `swift build` and
`swift test` passing is not. Debug builds generate procedural textures slowly, so
judge scene build times and frame rates with `-c release`.

## 5. Spotify and Apple Music integration

Owner: playback. Files: `Sources/Spin/Playback/`.

Sections 5.1 to 5.6 describe the Spotify bridge. Apple Music uses the same bridge class
(`SpotifyBridge(app: .appleMusic)`), the same list shapes and the same parser, with the
differences in §5.7. `PlayerApp` holds the per-app constants: bundle id, change
notification and `PlaybackSource`.

### 5.1 Never launch Spotify

`tell application` launches the target if it is not running, which would break
standalone mode. So every poll and every control is gated on a check that sends no
Apple event:

```swift
!NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty
```

Treat Spotify as running only when that application also reports
`isFinishedLaunching == true` and `isTerminated == false`. A Spotify that is still
starting or already quitting answers slowly or not at all, and a script that waits on
it blocks the main thread.

Also observe `NSWorkspace.didLaunchApplicationNotification` and
`didTerminateApplicationNotification` (on `NSWorkspace.shared.notificationCenter`) to
switch source at once, with a 5 s safety re-check. Scripts address the app with
`tell application id "com.spotify.client"`.

Put the running check behind a small injectable closure or protocol so the
not-running path can be tested without quitting the real Spotify.

The same rule holds for the Music app (`com.apple.Music`). Besides the check before each
poll and control on the main thread, the script queue checks again right before it runs
the Apple event, because the app may quit between the two and `tell application` would
launch it again.

### 5.2 Polling

Measured on this machine (Spotify 1.3.13): each property read is a separate Apple
event of about 8 to 10 ms. A full read of eight values takes 75 to 90 ms; a three-value
read takes about 30 ms; the first execution of a script takes about 250 ms. Therefore
polling is two-tier.

**Light poll**, every 1.0 s while Spotify is running:

```applescript
tell application id "com.spotify.client"
	with timeout of 1 second
		set s to 0
		if player state is playing then
			set s to 1
		else if player state is paused then
			set s to 2
		end if
		set p to player position
		try
			return {s, p, id of current track}
		on error
			return {s, p, ""}
		end try
	end timeout
end tell
```

**Full read**, only when the track id differs from the last one seen (and once at
start): the same script returning
`{s, p, duration of t, id of t, name of t, artist of t, album of t, artwork url of t}`
with `set t to current track` inside the `try`, and
`{s, p, 0, "", "", "", "", ""}` in the `on error` branch.

Both scripts were run against the installed Spotify and work as written.

Execution context: one `NSAppleScript` instance per script, compiled once, executed on
the **main thread** (the only context Apple documents as safe for `NSAppleScript`).
SceneKit renders on its own thread, so the 30 ms does not drop frames. Acceptance: the
median light poll stays under 40 ms; log a warning in debug builds when one exceeds
100 ms.

### 5.3 Reading the result

Read the returned `NSAppleEventDescriptor` as a typed list (`atIndex(1...)`, 1-based),
using `int32Value`, `doubleValue` and `stringValue`. Do not convert the result to a
string and parse it: number formatting depends on the user's locale.

Units, verified against the running app:

| Value | Type | Unit |
|-------|------|------|
| state | integer from the script | 0 stopped, 1 playing, 2 paused |
| `player position` | real | seconds |
| `duration` | integer | **milliseconds** (the scripting dictionary says seconds; it is wrong). Divide by 1000. |
| `id` | text | `spotify:track:...`, also `spotify:episode:...`, `spotify:local:...`, `spotify:ad:...` |
| `artwork url` | text | usually `https://i.scdn.co/image/...`; may be empty or not http(s) for local files |

Build a `Track` (duration in seconds; `artworkURL` only when the scheme is `https` or
`http`) and a `PlaybackSnapshot` with `source: .spotify` and `sampledAt` taken right
after the script returns. An empty id means no current track: `track = nil`,
`status = .stopped`. Publish with `store.update` after every poll.

### 5.4 Change notifications

Observe `DistributedNotificationCenter.default()` for
`com.spotify.client.PlaybackStateChanged`. Treat it only as a trigger: poll 0.1 s
later (after re-checking that Spotify is still running and not terminating). Do not
build state from its `userInfo`; the poll stays the single source of truth. This makes
play, pause and skip show up almost at once instead of up to 1 s late.

### 5.5 Controls

`PlaybackCoordinator.perform(_:)` maps `PlaybackCommand` to
`tell application id "com.spotify.client" to playpause`, `next track` and
`previous track` when the source is Spotify (same running gate, same main-thread
runner), and to the standalone player otherwise (§7). After sending a command to
Spotify, poll at 0.15 s and again at 0.6 s.

### 5.6 Errors

| Condition | Behaviour |
|-----------|-----------|
| Error -1743 (not permitted) | `store.setPermissionDenied(true)`, fall back to the standalone source, retry a light poll every 10 s. Clear the flag on the first success. |
| Error -600 or -609, or the running check fails | Treat as not running: switch to standalone. |
| Error -1712 (timeout) | Keep the last snapshot. Back off at once: poll every 3 s until one poll succeeds, so a hung Spotify costs at most one 1 s stall every 3 s. |
| Any other error | Keep the last snapshot and skip this tick. After five failures in a row, poll every 3 s until one succeeds. |
| Spotify running, no current track | `source: .spotify`, `status: .stopped`, `track: nil`. The scene shows a built-in cover and a still record. |

### 5.7 Apple Music and source selection

**Reading Music.** Scripts address `tell application id "com.apple.Music"`. Same two
tiers as Spotify, with these differences:

| Value | Music script |
|-------|--------------|
| state | `player state` playing = 1, paused = 2, anything else 0 |
| position | `player position` (seconds), read inside a `try` (a stopped player may refuse it) |
| id | `persistent ID of current track` (text) |
| duration | `duration of t` is in seconds. The script returns `(duration * 1000) as integer`, so the parser's millisecond rule applies unchanged |
| name, artist, album | each read in its own `try`, so a stream with a missing field still returns a track |
| artwork url | always `""`; covers come from §6.4 |

Controls are `playpause`, `next track` and `previous track` (same 1 s timeout, same
0.15 s and 0.6 s follow-up polls). The distributed notification
`com.apple.Music.playerInfo` is a trigger only, like Spotify's `PlaybackStateChanged`.
The Music side was written from the dictionary and compile-tested; see §16 for the live
checks.

**No idle wakeups.** A closed Music app has no safety re-check timer. The launch
notification starts a 30 s window of 1 s checks (Music is not "finished launching" the
moment the notification fires), then polling stops until the next launch or
`playerInfo`. Spotify keeps its 5 s re-check. A running but unobserved player polls
every 10 s, as before.

**Source selection.** Setting `musicSource` (menu "Music Source"): Auto (default),
Spotify, Apple Music. Both bridges poll and keep their latest snapshot, but only the
selected bridge writes the store (`setPublishing`). On a switch the new publisher
delivers its kept snapshot and cover at once. The choice is the pure function
`SourceSelector.choose` over `SourceCandidate?` values (nil = closed, denied, switched
off or not yet answered):

- Spotify or Apple Music forced: that app when it answers, else standalone. The other
  app is not polled at all, so it cannot raise a permission prompt.
- Auto, one app playing: that app.
- Auto, both playing: the one whose `playingSince` is newest. A tie keeps the last
  active app, then prefers Spotify.
- Auto, none playing: keep the last active app while it still answers. Otherwise take an
  answering app that is paused with a track, then any answering app. This goes beyond
  "else standalone" so that Spotify open and paused at launch keeps showing its cover.
- Auto, nothing answering: standalone.

The coordinator waits until every enabled bridge has reported once before it first
decides, so the standalone records never flash while a first poll is in flight.
Transport commands go to the active bridge, or to the standalone player. The
permission flag (§5.6) is the OR over enabled bridges, except that in Auto a denied app
stays quiet while the other one is the source.

## 6. Artwork

Owner: playback. Covers reach the rest of the app only as `Cover` values through
`store.showArtwork` and `store.setRecents`.

### 6.1 Loading

`ArtworkLoader` (private to the package) turns an artwork URL into a `CGImage`:

1. Memory cache (`NSCache`, about 16 images).
2. Disk cache in `~/Library/Caches/com.local.spin/artwork/`, file name = SHA-256 of
   the URL (CryptoKit).
3. Download with `URLSession` (10 s timeout), write the bytes to the disk cache.

Decode with `CGImageSource` off the main thread, downsampled to at most 1024 px, and
deliver on main. At start, prune the disk cache to the 200 most recently used files.

### 6.2 Showing

On a new track: compute `track.albumKey`. If it equals the current cover's id, do
nothing. Otherwise load the image and, if that track is still current when the image
arrives, call `store.showArtwork(Cover(id: albumKey, image: image))`. The previous
cover stays up while the new one loads, so there is no blank moment. The store moves
the replaced cover to the top of `recents` by itself.

Fallback: no URL, a non-http URL, or a failed download uses
`BuiltInArtwork.cover(BuiltInArtwork.fallbackIndex(forKey: albumKey))` under the same
`albumKey` id. No current track at all uses `BuiltInArtwork.coverItem(0)`.

### 6.3 Recents

The stack holds the previous covers, newest first, at most five, never the current
one. This is session history, not Spotify's listening history (which would need a
login).

- Persist: observe `store.$recents` and save the ids and, for real covers, their
  URLs under `SettingsKey.recentCoverIDs`.
- Restore at start: rebuild each cover from the disk cache or from `BuiltInArtwork`
  for `builtin:` ids. Skip entries whose file is gone.
- Pad: if fewer than three covers were restored, append built-in covers that are not
  already present until there are three, so the stack never looks bare. Then call
  `store.setRecents`.

### 6.4 Apple Music covers

A Music track has no artwork URL. The bridge gives it a pseudo URL
`spin-cover://applemusic/<sha-256 of lowercased "artist|album">`, so `albumKey`, the disk
cache, the memory budget and the recents ids all work as they do for Spotify. Nothing
leaves the machine under that scheme.

On a new track `ArtworkController` loads the pseudo URL from the cache only (memory,
then disk). On a miss it asks `AppleMusicArtworkProvider`:

1. `raw data of artwork 1 of current track`, run by the Music bridge on its script queue
   with a 5 s timeout. An empty result, an error, a track that moved on or a result that
   is not an image counts as no cover. Streamed Apple Music tracks often have none.
2. The free iTunes Search API:
   `https://itunes.apple.com/search?term=<artist album>&entity=album&limit=1`. Take
   `results[0].artworkUrl100` and swap `100x100bb` for `1000x1000bb` (https only), then
   download it (10 s timeout).
3. Otherwise the built-in fallback cover under `fallback:<key>`, with the usual 30 s
   retry back-off (§6.2).

Bytes from step 1 or 2 pass through `ArtworkLoader.store`: decoded downsampled to at most
1024 px, saved as a JPEG under the cache name of the pseudo URL, and put in the memory
cache. The cache is therefore keyed by artist and album, the 200-file prune applies, and
a restored recents id finds its cover on disk.

## 7. Standalone mode

### 7.1 Behaviour (owner: playback)

When Spotify is not running, or is not permitted, the source is `.standalone` and a
small built-in player drives the store:

- It cycles through `BuiltInArtwork.count` records (`BuiltInArtwork.track(i)`,
  `coverItem(i)`), starts on record 0 and starts **playing**, so the record spins.
- It keeps a position with the same `position` plus `sampledAt` scheme, publishes on
  every state change and once per second, and advances to the next record when one
  ends.
- `playPause` toggles it, `next` and `previous` change the record (`previous` within
  the first 3 s goes back one record, otherwise restarts the current one).
- Switching records goes through `store.showArtwork`, so built-in covers enter the
  recents stack like real ones.
- When Spotify launches, the standalone player freezes and the Spotify source takes
  over. When Spotify quits, the standalone player resumes where it was.

### 7.2 Built-in records (owner: bundle-art)

`BuiltInArtwork` supplies six original records: a 1024 px square cover drawn with Core
Graphics and matching metadata (title, artist, album, a duration between 150 and
260 s). The covers must look like real, varied album art (geometric, typographic,
gradient, pattern), read well at 100 px, and share nothing with existing album
designs or brands. Titles and artist names are invented. Drawing must be
deterministic and each cover is cached after first use. The function signatures in
the stub are fixed; `fallbackIndex(forKey:)` must stay stable across launches.

## 8. Scenes

### 8.1 Contract and shared rendering rules

Every scene is a class conforming to `SpinScene` (see `Core/SceneContract.swift` for
the exact contract). The class names `TurntableScene`, `ListeningRoomScene` and
`AfterHoursScene` are fixed because `SceneRegistry` constructs them.

- **Units and axes.** Metres at real-world scale. +Y up, +Z toward the viewer, +X to
  the viewer's right.
- **All in code.** Geometry from SceneKit primitives, `SCNShape`, extrusions, lathes
  and custom `SCNGeometry`. No model or image files.
- **Materials.** Every material is physically based, made with `PBR.material`. Use
  `TextureKit` and `Field` for albedo, roughness and normal maps so the three line up.
  Default to 512 px maps; use 1024 only on a hero surface.
- **Lighting environment.** Each scene must set `scene.lightingEnvironment.contents`
  to a procedural map from `TextureKit.environment` (or its own equivalent) and tune
  `lightingEnvironment.intensity`. Without it, metal and vinyl render flat and black.
  The scene, not the rig, owns all lights and the environment. Light cards are placed
  by azimuth and elevation; the convention was checked by render: azimuth 0 is +Z
  (the viewer's side, so the card reflects in the front of objects), 90 is +X, 180 is
  -Z, -90 is -X.
- **Motion.** Everything that moves (platter, tonearm, camera, fades) is driven by
  `SCNAction`. Do not use implicit `SCNTransaction` animation: it does not follow the
  snapshot tool's clock (§4.5) and cannot be checked.
- **Shadows.** At most two shadow-casting lights. Soft shadows (`shadowRadius`,
  `shadowSampleCount` 8 to 16), shadow maps up to 2048 px (4096 for one sun light).
- **Camera.** One camera node, exposed as `pointOfView`. `wantsHDR = true` with fixed
  exposure (no adaptation), plus bloom, ambient occlusion, vignette, depth of field and
  a little grain as the scene needs. In transparent mode none of these may be on
  (§8.3). Framing changes animate the camera node over about 0.8 s with ease in and
  out; with `animated == false` the camera jumps.
- **Aspect.** Framings are designed for 16:10 and must stay sensible from 4:3 to 21:9.
  `viewportDidChange(aspect:)` may adjust the field of view.
- **Input handling.** `apply` diffs against the previous input. Textures change only
  when `artwork?.id` or the recents ids change. `apply` forwards the input to the rig.
- **`animated == false`.** The scene must show the correct final picture with no
  actions or transactions pending. The snapshot tool and paused rendering rely on it.
- **Performance budget.** 60 fps at 2560x1600 on an M1. At most about 150k triangles,
  `init()` under 0.7 s in a release build, no more than one mirror-like `SCNFloor`
  (with `reflectionResolutionScaleFactor` at 0.5 or less).

### 8.2 The turntable rig (owner: turntable)

`TurntableRig` is one node holding the turntable, the now-playing sleeve and the
recents stack, laid out exactly as `RigMetrics` states. All three scenes add
`rig.node` to their scene and forward `apply` to it. The stub in the repository is a
placeholder with the true footprint, so room builders can frame cameras against it
today.

Rig space: origin on the supporting surface under the centre of the plinth; the front
of the turntable faces +Z. The whole rig fits in a box 1.40 m wide (X from -0.70 to
+0.70), 0.46 m deep and 0.42 m high. It carries no lights and no camera.

Every scene creates its own `TurntableRig`, and the app may hold all three scenes at
once. Generated textures and heavy geometry must therefore be built once and kept in
static caches, so a second and third rig cost almost nothing. A rig's `init()` should
take under 0.25 s in a release build the first time and under 0.03 s after that;
otherwise the rooms cannot meet their own 0.7 s budget.

**Turntable.**

- Plinth: 0.45 x 0.36 m, top at y = 0.062, on four feet. Real-wood veneer from
  `Field.wood` with a satin finish (roughness map, light normal map), softened edges,
  and a contrasting top plate or inlay. Small details sell the realism: a start/stop
  button, a speed knob, a pilot light that glows (emission) while spinning.
- Platter: machined aluminium (metalness 1, roughness around 0.3), a visible rim, a
  rubber or felt mat, and a chrome spindle.
- Record: 12-inch disc (`RigMetrics.recordRadius`), top face at
  `RigMetrics.recordCenter`. Glossy black vinyl with a groove normal map: concentric
  grooves, a lead-in band, a few smooth gaps between tracks, and the run-out area
  before the label. Aim for the characteristic streaks of light across the grooves; a
  shader modifier is allowed for that as long as the snapshot tool renders it.
- Label: a disc of radius `RigMetrics.labelRadius` at the record's centre showing the
  album cover, cropped to the circle, with a paper-like roughness and a spindle hole.
  It is a child of the spinning node, so its rotation makes the spin visible. With no
  artwork it shows a plain printed label.
- Tonearm: pivot at `RigMetrics.tonearmPivot` with a bearing housing and
  counterweight, a thin arm tube, a headshell with cartridge and stylus, an armrest
  and a cue lever. Model it as a yaw node (about +Y at the pivot) containing a pitch
  node (lift), so both motions are simple rotations.

**Motion.**

- Spin: about +Y through `recordCenter`, clockwise seen from above, at
  `RigMetrics.platterRadiansPerSecond` (33⅓ rpm, one turn every 1.8 s), accurate to 1%.
  Platter, mat, record and label turn together. Spin-up takes about 1.2 s and
  spin-down about 1.8 s, both eased.
- Play (`isSpinning` becomes true): the arm lifts, swings over the record, and lowers
  with the stylus on the groove that matches `progress` (radius about 0.146 m at 0,
  about 0.062 m at 1). Derive the yaw angles from the pivot position and the arm's
  effective length. While playing, each `apply` nudges the arm toward the new
  `progress` with a slow linear move.
- Pause (`isSpinning` becomes false): the arm lifts, returns to the armrest and
  lowers; the platter spins down. Whole sequence about 1.6 s.
- `animated == false`: set the final angles directly. If spinning, the rotation still
  has to run once the scene is live.

**Now-playing sleeve.** A 0.315 m square sleeve about 3 mm thick, standing on a small
easel or stand left of the turntable, centred at `RigMetrics.sleeveCenter`, leaning
back about 10 degrees and turned slightly toward the camera. The front shows the
cover; the back and edges are printed card. With no artwork it becomes a plain paper
inner sleeve with a centre cut-out. A cover change must not flash: cross-fade or swap
within one frame.

**Recents stack.** Up to five sleeves right of the turntable, centred at
`RigMetrics.stackCenter`, newest on top with its cover fully visible from the Mid
camera. Give each sleeve a small fixed offset and rotation (deterministic per slot) so
a strip of every lower cover shows and the pile looks hand-placed. Fewer covers means
fewer sleeves; none means no stack.

### 8.3 Turntable scene and transparent mode (owner: turntable)

**Studio.** The rig alone on a seamless studio sweep: a floor that curves up into a
backdrop with no visible horizon line, in a quiet neutral paper tone. Lighting is a
product-shot setup: a large soft key from the upper front left, a cooler rim light
from behind right to outline the platter and arm, fill from the environment map (two
or three soft light cards), contact shadows under the feet and sleeves, and ambient
occlusion. One fixed three-quarter hero camera, slightly above, showing turntable,
sleeve and stack. A very slow camera drift of a degree or two is welcome. `framing` is
ignored.

**Transparent mode** (`input.transparent == true`, switchable at run time on the same
instance):

- Hide the sweep and every backdrop element. Set `scene.background.contents` to clear.
- Turn off HDR and every post effect on the camera (bloom, ambient occlusion, depth
  of field, vignette, grain, colour grading). They can destroy the alpha channel.
- Keep lighting and the environment map so the rig still looks lit. A shadow-only
  catcher plane (`lightingModel = .shadowOnly`) under the rig is allowed if the
  alpha stays correct.
- Frame the camera so the whole rig fits a 3:2 viewport with a margin of about 6%.
- Acceptance check: `swift run Spin --snapshot turntable --transparent --size 570x380`
  gives a PNG whose corner pixels have alpha 0 and whose rig pixels have alpha 1.

### 8.4 Listening Room (owner: listening-room)

A cozy room in daylight. Warm, bright, lived-in.

- **Required elements.** A back wall in warm off-white plaster with a faint texture.
  A wooden floor in planks. A mid-century style console or sideboard against the
  wall, at least 1.6 m wide and 0.5 m deep (it must exceed `RigMetrics.minimumSurface`),
  with the rig on top. A window, off to one side, that sunlight comes through: the sun
  is a directional light, and real window geometry (frame, mullions) casts a soft
  window-shaped patch of light with mullion shadows across the wall and floor.
- **Dressing, pick at least four.** A leafy plant in a ceramic pot. Framed abstract
  prints on the wall (original, drawn in code). A woven rug. A pair of speakers. A
  short row of books or record spines in the console. A sheer curtain. A ceramic mug
  or vase. A skirting board.
- **Light.** Sun at about 5500 K, low and raking, with soft shadows. Sky fill and
  bounce from an environment map with a bright card where the window is. Ambient
  occlusion on. Gentle bloom, a slight warm grade, a light vignette.
- **Framings** (positions are starting points; tune them by looking at snapshots):
  - Wide: the whole vignette. Console, window light, plant, wall art, floor.
    Roughly 3.4 m back, lens around 40 degrees.
  - Mid: the console top fills most of the width. Turntable, sleeve and stack all
    clearly readable. Roughly 1.8 m back.
  - Close: the turntable fills the frame from a three-quarter angle above, focus on
    the record, shallow depth of field. The sleeve may be partly cropped but the label
    must be readable.
- The record label and sleeve art must be recognisable in Mid and Close, and the
  sleeve must be identifiable in Wide.

### 8.5 After Hours (owner: after-hours)

The same idea at night, in a different room. Moody, low-key, warm against cool.

- **Required elements.** Dark walls (deep green, navy or charcoal). A low sideboard in
  a dark wood or lacquer, large enough for the rig. A table lamp on or beside the
  sideboard that is the key light: a warm source (about 2700 K) with a glowing shade
  (emission plus bloom) and soft shadows. A window showing city glow: a field of
  soft, out-of-focus points of light (amber, cyan, magenta, white) drawn in code and
  placed outside the glass, with a cool wash of light spilling into the room.
- **Dressing, pick at least three.** Blinds or a curtain that break up the window. An
  amplifier with small glowing indicators or tubes. A glass or decanter. A stack of
  records leaning against the wall. A framed picture catching a little lamp light. A
  second, dim accent light.
- **Light.** The lamp is the only strong source; the pool of light falls on the
  turntable. Cool city light is fill, well below the lamp. A very dark environment
  map with a few coloured cards so the vinyl and metal pick up reflections. Bloom on
  the lamp, the indicators and the city lights. Stronger vignette. The picture must
  stay readable: blacks may be deep but the turntable, sleeve and stack are never
  lost in the dark.
- **Framings.** Wide, Mid and Close with the same intent as §8.4. In Wide the window
  and the lamp are both in frame. In Close the city lights turn to bokeh behind the
  record (depth of field).
- This room must not reuse the Listening Room's layout or code. Different furniture
  proportions, different composition.

## 9. Window behaviour

Owner: app-shell. Files: `Sources/Spin/App/`.

### 9.1 Modes

Two settings, `transparent` and `pinToDesktop`, give four window configurations.
Rebuild or reconfigure the window whenever either changes; the scene host view is
reused.

| transparent | pinToDesktop | Window | Level | Mouse |
|-------------|--------------|--------|-------|-------|
| off | off | Normal titled, resizable, closable window. Default 960x600, minimum 480x300, title "Spin", transparent title bar over full-size content. Frame autosaved. | normal | yes |
| off | on | Borderless, covers the main screen's full frame: a live wallpaper. Joins all Spaces, stationary, excluded from window cycling and Mission Control. | just below the desktop icons (`CGWindowLevelForKey(.desktopIconWindow) - 1`) | no (§9.2) |
| on | off | Borderless, clear, no shadow, sized by `DisplaySize.windowSize`, draggable by its background. Position remembered. | normal | yes |
| on | on | Same as the row above, but joins all Spaces and stays put. | just above the desktop icons (`desktopIconWindow + 1`), so it sits on the wallpaper under every app window | yes, whenever the desktop is exposed |

The default is off and on: wallpaper mode, with no normal window at launch. A
one-time migration (`wallpaperDefaultMigrated`) moves existing installs there too. The
menu shows the modes as a Display submenu: Wallpaper is (off, on), Window is
(off, off) and Floating is (on, off). The pinned transparent window (on, on) is shown
as Floating, and "Pin Floating to Desktop" toggles it.

### 9.2 Wallpaper mode has no mouse

A window below the desktop icon layer never receives mouse events, because Finder's
desktop window is above it. In that one configuration the app shell sets
`interaction.acceptsMouse = false`, the overlay never shows hover controls, and the
menu bar's Play/Pause, Next and Previous items (§10.1) are the way to control
playback. In every other configuration `acceptsMouse` is true.

In wallpaper mode the overlay must stay clear of the menu bar and the Dock: pad it by
the difference between the screen's `frame` and `visibleFrame`. Re-fit the window on
`NSApplication.didChangeScreenParametersNotification`.

### 9.3 Transparent mode

- The window, the scene view and the overlay host are all non-opaque with a clear
  background; the window has no shadow.
- Size comes from `settings.displaySize.windowSize` (390x260, 570x380, 840x560).
  Changing size keeps the window's centre.
- First position: bottom right of the main screen's visible frame with a 40 pt
  margin. Afterwards the position is remembered (keys prefixed `window.`).
- The window can be dragged from anywhere that is not a control. Make sure both the
  `SCNView` subclass and the overlay host allow it (`mouseDownCanMoveWindow`).

### 9.4 Hover and first click

Spin is almost never the active app, so:

- Hover is detected with an AppKit `NSTrackingArea` using `.activeAlways`,
  `.mouseEnteredAndExited` and `.inVisibleRect` on the host view. It writes
  `interaction.isHovering`. Do not rely on SwiftUI `onHover` for this.
- The overlay's hosting view returns `true` from `acceptsFirstMouse(for:)`, so the
  first click on a control acts instead of only focusing the window.
- Borderless windows should be non-activating panels so that using the controls does
  not take focus away from the app the user is working in.

### 9.5 Close keeps the app running

`applicationShouldTerminateAfterLastWindowClosed` returns false. Closing the normal
window hides it (`isReleasedWhenClosed = false`). "Show Window" in the menu brings it
back and activates the app. The app sets the accessory activation policy, so there is
no Dock icon even when run unbundled.

### 9.6 Scene host and update loop

The host is an `NSView` containing an `SCNView` and, above it, an `NSHostingView`
with `NowPlayingOverlay()` and the four environment objects (`store`, `settings`,
`power`, `interaction`).

`SCNView` setup: 4x multisampling, `autoenablesDefaultLighting = false`,
`allowsCameraControl = false`, clear background when transparent.

Scene lifecycle: build scenes lazily through `SceneRegistry.make` and keep them in a
dictionary by kind. When `settings.effectiveScene` changes, present the new scene with
a short fade and set `pointOfView`. Call `viewportDidChange(aspect:)` on layout.

Update loop, the app shell's most important job:

1. Subscribe to `AppEnvironment.shared.changes`. On each event call
   `scene.apply(env.sceneInput(), animated: !env.isRenderingPaused)`.
2. While the snapshot is playing and rendering is not paused, also apply once per
   second (a timer), so `progress` keeps moving the tonearm.
3. Rendering state, re-evaluated on every change and on window occlusion changes:
   - Paused by policy (`env.isRenderingPaused`): `scene.isPaused = true`,
     `view.isPlaying = false`, `view.rendersContinuously = false`. After each
     `apply(..., animated: false)` request one redraw, so the still picture keeps up
     with track changes.
   - Window hidden or fully occluded: stop rendering the same way.
   - Otherwise: `scene.isPaused = false`, `view.isPlaying = true`,
     `view.preferredFramesPerSecond = RenderPolicy.preferredFramesPerSecond(lowPower:)`.

Performance amendments (docs/perf-plan.md, steps 1, 2, 4, 5, 6, 8, 10):

- Rendering also stops when nobody can see the scene. `SpinVisibilityMonitor` reports
  `.covered` (other apps' opaque layer-0 windows cover 98 % or more of the window's
  visible area on two polls in a row; polls every 2 s, 1 s while covered) or `.away`
  (display asleep, session inactive, screen locked, screen saver). It fails open.
  The last frame stays on screen; the view is not released yet (plan step 3 is open).
- A settled idle scene (not spinning, no change in the last `RenderPolicy.settleTime`
  of 2.5 s) is paused like the Low Power case. The lock overlay follows the same rule
  and never pauses by policy (§9.7 keeps the rooms live in Low Power Mode).
- `RenderPolicy.preferredFramesPerSecond(lowPower:wallpaper:framing:animating:)`:
  Low Power 30; Wallpaper 30 for Wide and Mid; 60 in Close framing, while animating,
  and in the Window and Floating modes.
- Generated images are process-wide (`TextureCache`, `ListeningRoomMaterials.shared`,
  static environment maps, a cache of eight label images). A scene build must not
  create new images (§8.1).
- Spotify polls every 1 s while a Spin surface is observed (`PresenceState`), every
  10 s otherwise. `PlaybackStateChanged` still triggers a poll at once.
- The lock screen still waits 20 s (was 1.5 s) and flushes at once on screen saver
  start and on display or system sleep. It follows artwork, recents and play status
  only, not every environment change.
- `ArtworkLoader` keeps 8 images and 16 MB in memory and uses an ephemeral URL session.

Two things in §9 are verified only off screen or not at all on this OS version, and
the app shell must check them on screen and fall back if they fail:

- **Alpha.** The snapshot tool proves the scene keeps alpha in an offscreen render.
  Whether the live `SCNView` composites it over the wallpaper is for the app shell to
  confirm. If it does not, make the view layer-backed with a non-opaque layer and
  a clear `backgroundColor`, and check `isOpaque` on the window, the view and its
  layer.
- **Window levels.** If the level below the desktop icons hides the window entirely,
  or the level above them does not receive clicks, use `CGWindowLevelForKey(.desktopWindow) + 1`
  for the wallpaper and the normal level for the pinned transparent window, and say
  so in the final report.

### 9.7 Lock screen overlay

macOS draws the lock screen picture once, when the screen locks, so a desktop picture
goes stale while the user skips songs. Spin instead puts a live window above the lock
screen, with the private SkyLight API (`SkyLight.swift`, adapted from SkyLightWindow by
Lakr Aream, MIT License). It may break on a future macOS. If the SkyLight symbols are
missing, the overlay stays off and nothing else changes. Files in `Sources/Spin/App/`:
`SkyLight`, `LockScreenOverlay`, `LockScreenCoordinator`, `LockScreenLogic`,
`LockScreenClock`, `LockScreenStill`.

- **Lock and unlock.** `DistributedNotificationCenter` notifications
  `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked`. On lock the overlay fades
  in on the first screen; on unlock it fades out.
- **Window.** One `LockScreenPanel` (borderless, non-activating `NSPanel`), created once and
  moved once to a SkyLight space at level 400 (notification centre at screen lock). It is
  screen sized, at `CGShieldingWindowLevel`, `canJoinAllSpaces`, `canBecomeKey` and
  `canBecomeMain` false, `ignoresMouseEvents` true. It never takes focus or mouse, so the
  macOS password field keeps working.
- **Setting.** `liveLockScreen` (Bool, default on). Menu: one toggle, "Live Lock Screen".
  Migration, once, when the key is missing: the old `lockScreenMode` maps off to off and
  every other value to on; without it, the old `lockScreenEnabled` toggle maps false to
  off, anything else to on. The old `lockScreenMode` and `lockScreenBatteryThreshold`
  keys are then deleted. There is no Card layout, no Auto mode and no battery threshold.
- **Scene.** Always the full screen layout: the user's scene and framing (`settings.scene`,
  not transparent), live across the screen, on battery too, with title, artist and
  progress bottom left. There is no top gradient and no hole at the top.
- **Own clock** (`LockScreenClock`). Spin draws its own date and time at top centre, over
  the scene, where macOS draws its clock (which the opaque overlay hides). Date: SF Pro
  semibold 22 pt, baseline 9 % of the height below the top, text such as "Thursday,
  December 10". Time: SF Pro Rounded bold, 10.5 % of the screen height, baseline one cap
  height (0.72 x font size) plus 1.6 % of the height below the date baseline. Both are
  translucent white (0.88 and 0.9) with a soft shadow. 12 or 24 hour style follows the
  locale (`DateFormatter` template `jmm`, AM/PM mark dropped). A timer fires just after
  the next minute boundary (`delayToNextMinute`) and re-arms itself each time; the clock
  also redraws on lock. The geometry is `LockScreenClockLayout.make(in:)`.
- **Matching still.** macOS draws the lock screen from the desktop picture, captured when
  the screen locks, and that is what shows through the holes. While Live Lock Screen is
  on, Spin sets the desktop picture of the main screen to a still of the same scene, with
  no text and no clock, at the screen's pixel size (`LockScreenStillRenderer`, a fresh
  `SCNRenderer` on a background queue). `LockScreenSceneBuilder` builds both the live scene
  and the still, with the same camera, aspect, field of view, lighting and `SceneInput`,
  except that the still has the record at rest and progress 0. Re-render triggers
  (`LockScreenStillKey`): scene, framing and pixel size only, never a track change. Spin
  uses the current artwork when it renders. Renders wait 1.5 s after a change, run at
  launch and on screen size change, and retry up to 3 times. Files are
  `spin-<millis>-<id>.png` in `~/Library/Application Support/Spin/LockScreen/`, a new name
  each time (macOS caches by URL); the newest 2 stay. The desktop picture is set in every
  display mode; it only matters on the lock screen, because Wallpaper mode hides it behind
  Spin's own window.
- **Original wallpaper** (`OriginalWallpaperStore`, per screen and Space). Before the first
  set, Spin records the user's picture and its options. It never records one of its own
  files. Only a plain image file is recorded (png, jpg, heic, tiff, gif, bmp, webp, not in the
  idle asset store); for an Aerial, dynamic, folder or missing picture Spin sets nothing.
  The original is put back when Live Lock Screen is turned off, in
  `applicationWillTerminate`, and at launch when the toggle is off (crash recovery). The
  still is applied again on `activeSpaceDidChange`. The picture can only be read and set
  for the Space on screen, so a Space that Spin never restored keeps its still until the
  user visits it with Spin running.
- **Frame rate** (`LockScreenPolicy.framesPerSecond`). 60 fps on AC power, 30 fps on
  battery or in Low Power Mode. Spin does not pause the two rooms in Low Power Mode here:
  a frozen scene would look broken on a lock screen. The rate is chosen at lock time and
  checked again on every setting or Low Power change, on
  `IOPSNotificationCreateRunLoopSource` power notifications, and by a 30 s poll, while locked.
- **Holes.** One `CALayer` mask on the content view, built as one image
  (`LockScreenGeometry.maskImage`), is clear inside every hole and opaque elsewhere. The
  still behind the holes matches the scene, so the feathered edges cross-fade between
  identical imagery:
  1. The password area: 420 x 300 pt, centred at the bottom, 24 pt above the edge
     (`LockScreenGeometry.maskRect`), corner radius 64, feather 90.
  2. Windows of other apps (`LockScreenHoles.rects`). These holes are off by default, so
     the overlay covers panels such as the Isle music player and only Spin shows. The
     hidden default `debug.lockForeignHoles` (Bool) turns them on. While locked, Spin reads
     `CGWindowListCopyWindowInfo(.optionOnScreenOnly)` and keeps windows that are not
     owned by Spin's pid, have layer at least `CGShieldingWindowLevel() - 1`, alpha above
     0.01, touch the overlay's screen, and are smaller than 70 % of the screen in both
     width and height (this skips loginwindow and full screen shields). This is how the
     Isle app's music player panel (about 350 x 244 pt, centred, 50 to 72 % down) and its
     small panels stay visible. CG bounds (top left origin, global) are converted to the
     content view's coordinates (`contentRect(fromGlobal:screen:)`), padded 12 pt, kept
     inside the screen, rounded to whole points, with corner radius 22 and feather 24.
     The scan reads owner pid, layer, bounds and alpha only. It needs no Screen Recording
     permission and Spin asks for none.
  3. Schedule (`LockScreenScan`). A scan right after lock, then every 0.5 s for the first
     5 s, then every 2 s while locked. The mask is rebuilt only when the rounded, sorted
     rect set changes (`LockScreenHoles.changed`). Scanning stops on unlock.
- **Debug knobs.** Hidden, in UserDefaults only, no UI, read when the overlay is created:
  `debug.lockSpaceLevel` (Int, default 400, the SkyLight space level),
  `debug.lockWindowLevel` (Int, default `CGShieldingWindowLevel()`), and
  `debug.lockForeignHoles` (Bool, default false). They allow trying the overlay below the
  macOS lock UI without a rebuild. Once per lock (5 s after the lock, or at unlock if that
  comes first) Spin logs the windows seen with layer above 0 (owner, layer, bounds), the
  holes chosen and the knob values, with `os.Logger` subsystem `com.local.spin`, category
  `lockscreen`, level notice.
- **Cost.** The SCNView and scene exist only while locked: on unlock the view is paused
  (`isPlaying` false, `rendersContinuously` false), the scene is cleared and everything is
  released. The overlay reads `AppEnvironment.shared.store`. Nothing stops Spotify polling
  on lock or when a window is occluded; while locked, Spin also holds a
  `userInitiatedAllowingIdleSystemSleep` activity so App Nap cannot slow the polling.
### 9.8 Clean Desktop

Owner: app-shell. Files: `CleanDesktopLogic.swift`, `CleanDesktopSystem.swift`.

A "Clean Desktop" toggle in the Display submenu (`settings.cleanDesktop`, default on)
hides the desktop icons and desktop widgets so the live wallpaper looks clean. It acts
only in Wallpaper mode: the desktop should be clean when `cleanDesktop` is on and
`displayMode == .wallpaper`. The files stay on `~/Desktop`; only Finder's drawing of
them is switched off.

Spin is not sandboxed, so it writes three preferences:

- `com.apple.finder` `CreateDesktop` = false, then `/usr/bin/killall Finder` (Finder relaunches itself).
- `com.apple.WindowManager` `StandardHideWidgets` = true and `StageManagerHideWidgets` = true.

Writes use `CFPreferencesSetAppValue` and `CFPreferencesAppSynchronize`, checked by a
read-back. If the read-back differs, `/usr/bin/defaults` runs instead. It is not known
that WindowManager re-reads its keys while running, so whenever a widget key changes
Spin runs `/usr/bin/killall WindowManager` (launchd relaunches it). Finder and
WindowManager restart only when a key they read actually changed, once per change.

Safety, in the same pattern as the lock screen wallpaper:

- Before the first change Spin saves the original values in UserDefaults
  (`cleanDesktopOriginals`), telling "key absent" apart from a value. It never
  overwrites that record while a clean state is active.
- Spin restores exactly, deleting a key that was absent, when it leaves Wallpaper mode,
  when the toggle goes off, on quit, and at launch when a record exists but the desktop
  should not be clean (crash recovery). The record is removed after a restore.
- Mode flips are debounced by 1 second, so quickly switching modes restarts Finder at most once.
- The pure rules (desired state, record encode/decode, the write diff) and the manager are in
  `CleanDesktopLogic.swift`. The side effects sit behind `DesktopSystem`, and tests use a fake.

## 10. Menu bar

Owner: app-shell. A `MenuBarExtra` in menu style with an SF Symbol icon.

### 10.1 Items, in order

1. Now playing line, disabled: "Title · Artist", or "Nothing playing".
2. Play/Pause, Next, Previous. They call `store.perform`, which goes to the active
   source (§5.7). Then "Music Source": Auto, Spotify, Apple Music, with a check mark
   on `settings.musicSource`.
3. Display: Wallpaper, Window, Floating, with a check mark on `settings.displayMode`,
   then a divider and the "Clean Desktop" toggle (§9.8).
4. Scene: Listening Room, After Hours, Turntable, with a check mark on
   `settings.scene` when transparent mode is off. Choosing one calls
   `settings.select(scene:)`, which also leaves transparent mode.
5. Framing: Wide, Mid, Close. Disabled when
   `settings.effectiveScene.supportsFraming` is false.
6. Size submenu (Small, Medium, Large), enabled only in Floating.
7. "Pin Floating to Desktop" toggle, enabled only in Floating.
8. Hide Artwork When Paused toggle, then the "Live Lock Screen" toggle (§9.7).
9. Shown only when relevant: "Rendering paused in Low Power Mode" (disabled), and
   "Allow Music Access…" when `store.permissionDenied`, which opens
   `x-apple.systempreferences:com.apple.preference.security?Privacy_Automation`.
10. Launch at Login toggle (§10.3).
11. Show Window.
12. Quit Spin, with Command-Q.

### 10.2 Transparent mode and scenes

Transparent mode always shows the turntable rig with no backdrop, whatever
`settings.scene` says. The chosen scene is kept and comes back when transparent mode
is switched off. This rule is `AppSettings.effectiveScene`.

### 10.3 Launch at login

Use `SMAppService.mainApp`. The toggle shows `status == .enabled`; it is not stored
in UserDefaults. Turning it on calls `register()`, off calls `unregister()`. On an
error show an alert with the message. If the status is `.requiresApproval`, call
`SMAppService.openSystemSettingsLoginItems()`. When the process is not running from
an app bundle (`Bundle.main.bundleIdentifier == nil`), disable the item.

## 11. Low Power Mode

`PowerMonitor` publishes `isLowPower` from `ProcessInfo.isLowPowerModeEnabled` and
`NSProcessInfoPowerStateDidChange`. `RenderPolicy.isPaused(scene:lowPower:)` is true
for the two rooms in Low Power Mode.

While paused, a room shows a still frame. The still follows the music: on a track
change or play/pause the app shell applies the new input without animation and redraws
once, so the cover, the stack and the tonearm pose stay correct. The platter does not
turn. The overlay keeps updating (it is cheap) and shows a small "Paused for Low Power
Mode" note. The Turntable scene and transparent mode keep rendering at 30 fps.
Rendering resumes by itself when Low Power Mode ends or the user picks the Turntable
scene.

To test this without touching the system setting, launch with the environment
variable `SPIN_SIMULATE_LOW_POWER=1`. `PowerMonitor.isLowPower` is then true for the
whole run.

## 12. Overlay

Owner: overlay. Files: `Sources/Spin/Overlay/`. The root view is
`NowPlayingOverlay`, created with `NowPlayingOverlay()` and fed by the environment
objects `NowPlayingStore`, `AppSettings`, `PowerMonitor` and `InteractionState`.

### 12.1 Content

- Track title and artist from `store.snapshot.track`. Long text truncates with an
  ellipsis. No track: "Nothing playing".
- Progress bar with elapsed and total time (`m:ss`, monospaced digits). The bar reads
  `snapshot.position(at:)` inside a `TimelineView` (a tick every 0.5 s is enough) so
  it moves between polls. It freezes when paused and hides when the duration is 0.
- No cover thumbnail: the art lives in the 3D scene, and the hide-art rule should not
  need a second implementation.
- Notes, one line, shown only when relevant: the Spotify permission hint when
  `store.permissionDenied` ("Allow Spin to control Spotify in System Settings >
  Privacy & Security > Automation", clickable, same URL as §10.1), and "Paused for
  Low Power Mode" when `RenderPolicy.isPaused(scene: settings.effectiveScene,
  lowPower: power.isLowPower)`.

### 12.2 Hover controls

Previous, Play/Pause and Next as round buttons with SF Symbols, at least 32 pt hit
targets, on a material background. The centre icon follows `snapshot.status`. They
fade in within 0.15 s when `interaction.isHovering && interaction.acceptsMouse`, and
fade out about half a second after the pointer leaves. Each calls
`store.perform(...)`. No optimistic state: the playback package re-polls within
0.15 s. Give every button an accessibility label.

### 12.3 Layouts

- Standard (transparent off): the text block and bar sit bottom left with generous
  padding, bar about 260 pt wide; the controls sit beside or above it. Text must stay
  legible over a bright room and a dark one: use a soft shadow or a thin material
  backing.
- Compact (transparent on): one small capsule at the bottom centre with title and
  artist on a single line and a thin bar. On hover the controls appear in or above the
  capsule. It must work at 390x260 with 11 pt text.
- Everything except the buttons and the permission hint is transparent to hit
  testing, so dragging the transparent window works through the overlay.

## 13. Settings persistence

`AppSettings` stores each value in `UserDefaults.standard` as it changes and reads it
at launch. Views bind to it as an environment object.

| Key | Type | Default | Meaning |
|-----|------|---------|---------|
| `scene` | `SceneKind` raw value | `listeningRoom` | Chosen scene |
| `framing` | `Framing` raw value | `mid` | Framing for the rooms |
| `transparent` | Bool | false | Transparent mode |
| `displaySize` | `DisplaySize` raw value | `medium` | Window size in transparent mode |
| `pinToDesktop` | Bool | true | Desktop-level borderless window |
| `wallpaperDefaultMigrated` | Bool | false | One-time move to wallpaper mode has run |
| `liveLockScreen` | Bool | true | Live lock screen overlay (§9.7). Replaces the old `lockScreenMode` and `lockScreenBatteryThreshold`, which are deleted on first launch |
| `lockScreenOriginalWallpapers` | written by older versions | empty | The user's own desktop pictures, kept only until they are restored |
| `musicSource` | `MusicSourceSetting` raw value | `auto` | Which player feeds Spin (§5.7) |
| `hideArtWhenPaused` | Bool | false | Plain sleeve and label while not playing |
| `recentCoverIDs` | written by playback | empty | Recents stack (§6.3) |
| `window.*` | written by app-shell | none | Window positions |

Launch at login is read from the system, not stored.

## 14. Packages and file ownership

Ownership is by path. A package edits only its own paths, adds new files only inside
them, never edits Core, and never changes a stub's type names or signatures. If a
build fails in someone else's file, report it instead of fixing it. A change that
seems to be needed in Core is written up in the package's final report, not made.

All packages compile into one module, so three naming rules prevent collisions when
the work is merged:

1. **File names are unique across the whole target.** SwiftPM refuses two files with
   the same base name even in different folders (checked: "multiple producers"). Every
   new file starts with its package's prefix from the table below, for example
   `ListeningRoomMaterials.swift`, never `Materials.swift`.
2. **Top-level names carry the same prefix** or are nested inside one of the package's
   own types. No bare `Palette`, `Constants`, `deg(_:)` at file scope.
3. **Extensions on system or Core types are `private` or `fileprivate`.** Two packages
   adding `extension SCNNode { func addChild... }` would collide otherwise. Test
   classes follow rule 2 as well.

Other packages' files are stubs until the merge. Rely on their signatures and on what
this document says they will do, not on what the stub happens to do today.

| Package | Prefix | Owns | Implements | Read |
|---------|--------|------|------------|------|
| playback | `Playback`, `Spotify`, `Standalone`, `Artwork` | `Sources/Spin/Playback/**`, `Tests/SpinTests/Playback/**` | `PlaybackCoordinator` (Spotify bridge, standalone player, artwork loader, recents) | §3, §5, §6, §7.1 |
| turntable | `Turntable` | `Sources/Spin/Turntable/**`, `Tests/SpinTests/Turntable/**` | `TurntableRig`, `TurntableScene` | §3, §4.5, §8.1, §8.2, §8.3 |
| listening-room | `ListeningRoom` | `Sources/Spin/Scenes/ListeningRoom/**`, `Tests/SpinTests/ListeningRoom/**` | `ListeningRoomScene` | §3, §4.5, §8.1, §8.2 (layout only), §8.4 |
| after-hours | `AfterHours` | `Sources/Spin/Scenes/AfterHours/**`, `Tests/SpinTests/AfterHours/**` | `AfterHoursScene` | §3, §4.5, §8.1, §8.2 (layout only), §8.5 |
| overlay | `Overlay`, `NowPlaying` | `Sources/Spin/Overlay/**`, `Tests/SpinTests/Overlay/**` | `NowPlayingOverlay` | §3, §9.2, §9.4, §11, §12 |
| app-shell | `Spin`, `App` | `Sources/Spin/App/**`, `Tests/SpinTests/App/**` | `SpinApp`, window, scene host, menu, launch at login | §3, §9, §10, §11, §13 |
| bundle-art | `BuiltIn` | `scripts/**`, `Sources/Spin/Artwork/**`, `Tests/SpinTests/Artwork/**`, `README.md` | `scripts/bundle.sh`, `scripts/make-icon.swift`, `BuiltInArtwork` | §4.3, §4.4, §7.2 |

Core (architect only): `Package.swift`, `.gitignore`, `docs/spec.md`,
`Sources/Spin/main.swift`, `Sources/Spin/Core/**`, `Tests/SpinTests/CoreTests.swift`.

## 15. Decisions and known limits

- **Transparent mode is its own display mode.** It always shows the turntable rig and
  ignores the scene and framing choice until it is switched off (§10.2).
- **Hide artwork covers the sleeve and the label only.** The recents stack stays
  visible. "Paused" here means any state other than playing.
- **Standalone spins.** With Spotify closed the built-in record plays, with a
  progress bar and working controls (§7.1).
- **Recents are session history,** persisted across launches and padded with built-in
  covers to at least three (§6.3). Reading Spotify's real history would need a login.
- **Wallpaper mode has no hover controls** (§9.2). The menu bar transport items cover
  it.
- **Low Power still frames follow the music** but do not animate (§11).
- **Apple Music is read through the Music app,** not MusicKit, so it needs no developer
  account or network login. Only Music's own scripting data is available: no queue and
  no listening history (§5.7).
- **Automation permission resets after rebuilds** with an ad-hoc signature (§4.4).
- **Spotify's reported duration is in milliseconds,** despite its dictionary (§5.3).
- **A 30 ms main-thread poll once per second** is accepted in exchange for using
  `NSAppleScript` only where Apple documents it as safe (§5.2).
- **One display.** Pinned modes use the main screen.
- **The lock screen overlay uses private API.** SkyLight may change in any macOS release and
  can break the overlay. It is untested on a real lock screen in this build (§9.7).

## 16. Manual test plan

Run after all packages are merged, from `build/Spin.app`.

1. Launch with Spotify closed. A built-in record spins, the overlay shows its title
   and a moving bar, the stack shows three covers, and Spotify does not open.
2. Start Spotify and play a track. Within about 2 s the sleeve and the label show the
   cover and the overlay shows the track. Approve the Automation prompt on first run.
3. Pause in Spotify. The platter slows and stops, the tonearm returns. Resume: it
   goes back onto the record.
4. Skip through three albums. The stack grows, newest on top.
5. Choose Display > Window. Hover the window while another app is frontmost. Controls appear; one click on
   Next changes the track.
6. Switch scenes and framings from the menu. Each change is smooth.
7. Turn on Hide Artwork When Paused and pause. Sleeve and label go plain; the stack
   stays.
8. Choose Display > Floating. The rig floats over the wallpaper with clean edges. Try
   all three sizes and drag it.
9. Choose Pin Floating to Desktop, then Display > Wallpaper. The scene becomes the
   wallpaper behind the desktop icons; the menu transport items still work.
10. Enable Low Power Mode. The rooms freeze but follow track changes; the Turntable
    scene keeps moving.
11. Choose Display > Window and close the window. The menu bar icon stays. Show Window brings it back.
12. Toggle Launch at Login and check System Settings > General > Login Items.
13. Quit Spotify. The app returns to the built-in records.
14. Quit and relaunch Spin. Settings and the recents stack are restored.
15. First launch with no saved settings opens no normal window: the scene is the wallpaper.
16. Existing install: launch with settings from the older version. Check that the
    display mode and the Live Lock Screen toggle (off if the old mode or toggle was off, otherwise on) are migrated as the spec says.
17. With Live Lock Screen on, lock the screen. The full scene shows live; skip songs from
    the keyboard and it follows. The password field stays visible and usable, and the
    clock is readable.
18. Unplug the Mac, lock again: the same full scene shows at 30 fps. Plug in while locked:
    it goes to 60 fps within 30 s. Turn the toggle off: the lock screen stays plain.
    With the Isle app's music player on the lock screen, the panel stays visible and clear,
    also when it appears a few seconds after the lock.
19. Unlock: the overlay fades out. Activity Monitor shows Spin's CPU near idle.
20. Upgrade check: with a still of ours set as the desktop picture and a saved original,
    launch. Your own wallpaper comes back and the old still files are deleted.
21. Upgrade check on two Spaces: set a still of ours and a saved original on two Spaces,
    launch on the first. Only the first Space is restored and the still files stay.
    Switch to the second Space: its wallpaper comes back, then the still files are deleted.
22. Apple Music: open Music and play a library track. Spin switches to it within a second
    or two, with the cover. Play an Apple Music streaming track with no local cover: the
    cover arrives from the online lookup. Pause: the pause shows at once. Hover controls
    and the menu items control Music.
23. Start Spotify too. Auto follows whichever started playing last. Pause both: the last
    one stays up, paused. Set Music Source to Spotify, then Apple Music: only that app
    is used, and the other is not polled. Quit Music: Spin falls back to Spotify or
    the built-in records. Activity Monitor shows no Spin wakeups while neither app runs.
