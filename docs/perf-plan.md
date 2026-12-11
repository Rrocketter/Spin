# Spin: performance plan

Status: plan, not yet implemented. Written 2026-12-11 against commit 0760a59.
Section numbers such as §9.6 refer to `docs/spec.md`.

## 1. Goal

Spin should cost almost nothing when nobody can see it, and much less than today when
somebody can. The picture on screen stays the same.

| State | CPU target | Footprint target | Today |
|-------|-----------|------------------|-------|
| Desktop covered, display asleep, or locked with the display asleep | under 1 % | 250 MB or less, 200 MB as the stretch goal | 20 to 67 % CPU, 1666 to 1818 MB |
| Visible, music paused or stopped | under 1 % after a 2.5 s settle | same as visible and playing | renders at 60 fps |
| Visible and playing, Wallpaper mode | under 15 % | 650 MB or less (see §7 for why not 400) | 20 to 67 % |

The request was a footprint under 400 MB. That is reachable in the covered and asleep
states, which is where a wallpaper spends most of its day. It is not reachable while a
full-screen HDR scene is on a 3456x2234 panel unless the scene is rendered at a lower
resolution, and that is a visible loss. §7 has the arithmetic and §5 has the reserve
lever if the user wants to trade sharpness for memory.

## 2. What was measured

The investigator findings were checked against the code and against the running process
(pid 61091, up 12 h 25 min, Wallpaper mode, Listening Room, built-in Liquid Retina XDR
at 3456x2234 pixels, 1728x1117 points, M3 Pro, 36 GB). Numbers below are from that
check unless marked as the baseline.

| Fact | Evidence |
|------|----------|
| Spin renders at full rate while the desktop is covered. | A window at (0, 33) sized 1728x1084 covered everything below the menu bar. `window.occlusionState` still said visible, the SceneKit render queue was busy in 736 of 1232 samples, and CPU read 20 to 37 %. The baseline read 66.7 %. |
| Render CPU is mostly draw-call encoding. | Of the 535 on-CPU render samples: main scene pass 194, a second node pass 116, encoder setup 61, mip generation 32. The other 201 samples were waiting for a drawable. |
| 842 MB of the 1666 MB footprint is CG Raster Data. | `footprint`: 2436 regions. `vmmap`: 815 regions of about 1 MB (one 512x512 RGBA map each), 15 of 1.6 MB (640x640 Spotify covers), 4 of 4 MB (1024x1024 built-in covers). `leaks` reports 771 unreachable `CGImage` roots. |
| The graphics footprint is 654 MB: 513 MB unmapped graphics, 90 MB IOSurface, 51 MB IOAccelerator. | IOSurface is three 30 MB drawables. The largest unmapped regions are 80.3, 59.6, 30.0, 16.1, 14.9 and three of 14.8 MB. There are also 44 purgeable regions of 4 MB each (176 MB) that are not yet identified. |
| A coverage check is cheap. | `CGWindowListCopyWindowInfo` for the windows above Spin's window: median 0.45 ms, 8 windows, no permission needed. |

Corrections to the investigator findings:

- The display is 3456x2234, not 5120x2880 or 2560x1600. Every estimate based on those
  sizes is off.
- No region is large enough to be a stored 4x multisample target (236 MB for one
  rgba16Float target at this size). The multisample targets are probably memoryless on
  this GPU. The claimed memory savings from lowering MSAA are therefore unproven.
- The 59.6 MB region matches one full-resolution rgba16Float target (7.72 M pixels x
  8 bytes). The 80.3 MB region is probably the same target with a mip chain, which fits
  the mip generation seen in the sample. Neither is confirmed. The 4096x4096 sun shadow
  map (64 MB as 32-bit depth) does not appear as its own region.
- Spotify covers arrive at 640x640, so `ArtworkLoader.maxPixels = 1024` rarely matters.
  The cover cache holds about 26 MB, not 64 MB.
- `TurntableScene.swift:89-94` turns the camera effects off for transparent mode, not
  for Low Power Mode. It is not a precedent for dropping HDR or ambient occlusion.
- The leak mechanism is inferred, not proven. Nobody captured an allocation stack. The
  plan starts with a reproduction (step 0) and the memory targets depend on its result.
- The lock screen still key includes the cover and the recents on purpose (commit
  5d040dc), while §9.7 still says "never a track change". The code is right for Close
  framing, where the record can sit behind the password hole. The spec text is stale.

## 3. Rendering state machine

One value decides what the scene host does. It has an order of priority: the first row
that applies wins.

| # | State | Applies when | Scene host | Frame rate | Timers and polling |
|---|-------|--------------|-----------|-----------|--------------------|
| 1 | Away | Display asleep, session not active, screen locked, or screen saver running | Paused. View released after 5 s behind a still of the last frame (step 3). | 0 | Coverage poll off. Spotify poll every 10 s plus change notifications, unless the lock overlay is showing. |
| 1a | Locked, overlay live | Screen locked, Live Lock Screen on, display awake | Host as in row 1. The lock overlay is the one live view. | Overlay: 30 while the record spins (60 in Close until step 6 is settled), 0 when idle, 0 when the display sleeps | Spotify poll every 1 s. Overlay progress tick every 1 s while spinning. |
| 2 | Covered | Other apps' opaque normal-level windows cover 98 % or more of the area below the menu bar, on two polls in a row | Paused. The last frame stays on screen. View released after 60 s behind a still (step 3). | 0 | Coverage poll every 1 s. Spotify as in row 1. No progress timer, no overlay timeline. |
| 3 | Low Power pause | `RenderPolicy.isPaused` (the two rooms in Low Power Mode), as today | Paused. One redraw per change. | 0 | As today. |
| 4 | Transition | Scene cross-fade running | Rendering | 60 | |
| 5 | Visible, moving | The record spins, or an animated change happened in the last 2.5 s | Rendering | Wallpaper: 30 (60 in Close framing until the check in step 6 passes), 60 during the 2.5 s after a change. Window and Floating: 60. Low Power: 30. | Coverage poll every 2 s. Spotify poll every 1 s. Progress tick every 1 s. |
| 6 | Visible, idle | Not spinning and no animated change in the last 2.5 s | Paused. A change reopens row 5 for 2.5 s. | 0 | Coverage poll every 2 s. Spotify poll every 1 s. |

The lock overlay is a second surface with the same rules (row 1a). While the screen is
locked, the host is in row 1 and the overlay is the only thing that renders. The
overlay itself uses rows 5 and 6, never row 3, and it stops when the display sleeps.

Three rules keep this safe:

- Covered means frozen, never blank. The menu bar and the Dock are translucent, and
  Mission Control can reveal the desktop before a poll notices. The last frame, or a
  still of it, is always on screen.
- Fail open. If the window list is empty, a value is missing, or the answer is unclear,
  the state is Visible.
- A pause that starts from a notification needs a polled way out. If the notification
  that ends it never arrives, the wallpaper must not stay frozen.

The 2.5 s settle time covers the longest action in the rig: spin-down 1.8 s, tonearm
return 1.6 s, camera move 0.8 s, pilot lamp 0.4 s (`TurntableRig.swift`,
`ListeningRoomCamera.swift`, `AfterHoursScene.swift`). The only repeating action in the
whole target is the platter spin, so "not spinning and settled" means nothing moves.

## 4. Work, biggest win first

Every step names its owner by the packages of §14. Core changes are the architect's.
Each step is one commit, with `swift build` and `swift test` green.

### Step 0. Baseline and leak reproduction (prerequisite)

Owner: Core (`Core/SnapshotTool.swift`).

The numbers above come from a process that has run for 12 hours. Take a clean baseline
with the protocol in §8 before changing anything.

Then find out what leaks. Add a soak mode to the snapshot tool:

```
swift run -c release Spin --soak <scene> --count N [--render] [--off-main]
```

It builds a scene through `SceneRegistry.make`, applies a cover that is a newly created
640x640 `CGImage` each round (a flat colour is enough), optionally renders one 640x400
frame with a fresh `SCNRenderer`, releases everything, and repeats. The covers must be
new images: `BuiltInArtwork` caches its six for the life of the process, so they would
hide a leak that happens once per cover. Run it under
`MallocStackLogging=1 leaks --atExit -- .build/release/Spin --soak listeningRoom --count N ...`
for N = 5 and N = 20, in three forms: build only on the main thread, build and render on
the main thread, build and render on a background queue. Record the count of
`ROOT LEAK: <CGImage` lines, the allocation stacks, and CG Raster Data from `footprint`.

| Result | Meaning | Consequence |
|--------|---------|-------------|
| Leaks grow with N in all three forms | Images leak whenever a scene or material that used them dies | Step 2 as written caps it: no new images are made after the first build. |
| Leaks grow only with `--render`, or only with `--off-main` | The renderer path or the off-main release leaks | Step 2 still caps it. Also keep the still renderer's scene build on one queue and release it inside the autorelease pool (step 5). |
| Leaks grow with the cover changes even when the room maps are shared | SceneKit over-retains every image it is handed | Step 2 is not enough for covers. Use plan B in step 2. |
| No growth | The 12 h process leaked through a path the soak does not reach | Repeat with the app itself: 20 album changes with Live Lock Screen on, then off. |

Run the same soak again after step 2. With the room maps shared, anything that still
grows with N comes from the covers, so that second run is the test for the third row.

### Step 1. Stop rendering when nobody can see the scene

Owner: app-shell, with one Core addition. Saving: all render CPU and GPU in the baseline
case, 20 to 67 % down to under 1 %. Visual cost: none. The scene resumes at most one
poll (1 s) after the desktop is uncovered, and until then the last frame is showing.

The cause is `SpinSceneHostView.windowVisibilityChanged()` (line 204). It trusts
`window.occlusionState`, which stays visible for a window at desktop level. Nothing
listens for display sleep, lock or session changes in the render path.

New file `Sources/Spin/App/SpinVisibilityMonitor.swift`, with the pure rule next to
`SpinRenderState` in `SpinWindowConfiguration.swift` so tests reach it:

```swift
struct SpinCoverWindow: Equatable { var bounds: CGRect; var layer: Int; var alpha: Double; var ownerPID: pid_t }

enum SpinCoverage {
    static let hiddenFraction = 0.98
    /// Windows that can hide the scene: layer 0, alpha 0.95 or more, not ours.
    static func covering(_ windows: [SpinCoverWindow], ownPID: pid_t) -> [CGRect]
    /// Share of `area` under the union of `rects`, sampled on a 48 x 30 grid.
    static func fraction(of area: CGRect, coveredBy rects: [CGRect]) -> Double
    static func isCovered(area: CGRect, windows: [SpinCoverWindow], ownPID: pid_t) -> Bool
}

enum SpinPresence: Equatable { case live, covered, away }
```

The monitor, main thread only:

- Reads `CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow, .excludeDesktopElements], CGWindowID(window.windowNumber))`
  and keeps owner pid, layer, bounds and alpha. This is the same kind of read
  `LockScreenCoordinator.otherWindows()` already does without Screen Recording
  permission.
- Area: the Spin window's frame clipped to its screen's `visibleFrame`, in global
  display coordinates (see `LockScreenCoordinator.cgFrame(of:)` for the conversion).
  Using the visible frame matters. In the measured layout the covering window leaves
  the 33 pt menu bar strip free, which is 3 % of the screen, so a rule on the full
  screen frame with a 97 % threshold would never fire.
- Only layer 0 windows count. System layers hold full-screen windows that are clear
  (Notification Centre, click shields) and still report alpha 1.
- Polls every 2 s while live (tolerance 0.5 s) and every 1 s while covered (tolerance
  0.2 s). Checks at once on `NSWorkspace.didActivateApplicationNotification`,
  `activeSpaceDidChangeNotification`, `didHideApplicationNotification`,
  `didUnhideApplicationNotification`, `didTerminateApplicationNotification`,
  `NSApplication.didChangeScreenParametersNotification` and on the window's own
  occlusion notification. Goes to covered after two covered polls in a row, and back
  to live on the first poll that is not covered.
- Away comes from `NSWorkspace.screensDidSleepNotification` and
  `screensDidWakeNotification`, `sessionDidResignActiveNotification` and
  `sessionDidBecomeActiveNotification`, and the distributed `com.apple.screenIsLocked`
  and `com.apple.screenIsUnlocked`. The screen saver sets away on
  `com.apple.screensaver.didstart`; while that flag is set the monitor checks every 5 s
  that a window at `CGWindowLevelForKey(.screenSaverWindow)` still covers the screen
  and clears the flag when it does not. Wake, unlock and session-active clear it too.

`SpinSceneHostView` owns one monitor, started in `viewDidMoveToWindow()`. Its
`windowVisible` becomes "occlusion says visible and presence is live".
`SpinRenderState.decide` needs no new rule for this step: `windowVisible == false`
already pauses the scene, stops the view and keeps the last frame. On the way back to
live, `windowVisibilityChanged()` already calls `applyCurrentInput()`, so the tonearm
and cover catch up.

Core addition in `Core/AppEnvironment.swift`: a `PresenceState` object on
`AppEnvironment` with `@Published var isObserved = true`. It is true while a person can
see a Spin surface: the main window is live, or the lock overlay is showing with the
display awake. Only the app shell writes it. It is not merged into `changes`. Step 7
sets the lock overlay half of it and step 8 reads it.

Tests (`Tests/SpinTests/App/SpinWindowConfigurationTests.swift`): the measured layout
(area 0, 33, 1728, 1084 and one window with the same bounds) is covered; two half
windows are covered; 80 % is not; a window with alpha 0.5, a window on layer 3 and a
window of our own pid do not count; an empty list is not covered.

To check on screen: Mission Control, Show Desktop, Stage Manager, a full-screen Space, a
second Space with no windows. Log the window list while each is active. If Mission
Control or Show Desktop leaves the old window bounds in the list, the wallpaper stays
frozen while it is revealed. That is a still frame, not a blank one, but it should be
fixed by treating the state as live while the Dock process owns a full-screen window
above layer 0. Confirm the Dock window exists before adding the rule.

### Step 2. One set of textures per process

Owner: Core (`Core/TextureKit.swift`), listening-room, after-hours, turntable. Saving:
about 750 to 800 MB of the 842 MB of CG Raster Data after a long session, and all the
time scene builds spend regenerating maps. Visual cost: none, the images are identical.
The saving is conditional on step 0.

Today every scene build regenerates every map. `ListeningRoomScene.init` (line 15)
creates a new `ListeningRoomMaterials()`, which is 7 map sets of 3 images plus sky,
spines and prints, about 26 images of 1 MB, plus a 2 MB environment map in
`ListeningRoomLighting.install`. `AfterHoursMaterials` generates inside each material
function. Builds happen on every scene switch (`SpinSceneHostView.present`), on every
lock (`LockScreenContentView.handleChange`), and for every still
(`LockScreenStillRenderer.renderScene`), which today means every album change. On top
of that, `TurntableRig.updateArtwork` (line 61) draws a new 512x512 label image for
every cover change in every rig.

Changes:

- `TextureKit`: add a small lock-protected `TextureCache.image(_ key: String, _ make: () -> CGImage) -> CGImage`.
  It must be safe from two threads because the still renders on `spin.lockscreen`.
- `ListeningRoomMaterials`: `static let shared`, used by `ListeningRoomScene.init`. The
  environment map in `ListeningRoomLighting` becomes a `static let`.
- `AfterHoursMaterials`: route each generated image through `TextureCache` with a key
  made of the function and its parameters. `environment()` becomes a `static let`.
- `TurntableAssets` is already static. The label is the exception. Preferred fix: stop
  drawing a label image per cover. Put the cover image itself on
  `deck.labelMaterial.diffuse` with a `contentsTransform` for the transpose and the
  aspect fill, and move the ring and spindle hole into one shared static image on
  `multiply`. The label is a disc, so the corners of the square cover are never
  sampled. The plain label for "no art" becomes one static image. This removes one
  image and one GPU texture per album. If the mapping cannot be matched, fall back to
  a lock-protected cache of the last 8 label images by cover id.
- Share images only. Do not share `SCNScene`, `SCNNode` or `SCNMaterial` objects between
  scene instances: the still's scene is used off the main thread and §3.3 keeps
  everything else on main. (`TurntableAssets` already shares some static materials
  across threads. Leave that as it is and do not add to it.)
- Keep dropping the hidden scene after a cross-fade (`SpinSceneHostView.swift:285`).
  With shared images a rebuild is geometry only, and two live scenes would hold two
  sets of shadow maps.

Plan B, only if step 0 shows that covers leak one by one: hand SceneKit `MTLTexture`
objects instead of `CGImage`s for covers (MetalKit texture loader on the default
device, sRGB, with mipmaps), so no CG image is retained by SceneKit at all.

Tests: building `ListeningRoomScene` twice leaves `TextureCache` with the same number of
entries and returns the identical image object. Visual gate: the nine snapshots of §8
are unchanged except for the label, which is compared by eye in Close framing.

### Step 3. Release the view when nothing shows

Owner: app-shell. Saving: the drawables (90 MB) and the render targets and scene
textures (most of the 513 MB of unmapped graphics and the 51 MB of IOAccelerator) while
away or covered. Visual cost: on return, a still of the last frame shows until the new
view has drawn, expected under 1 s. If the cover changed meanwhile, the old cover is
visible for that moment.

This is what brings the covered state under 250 MB. It depends on steps 1 and 2:
without the texture cache a rebuild regenerates every map.

In `SpinSceneHostView`:

- `scnView` becomes optional and is created by a factory method that holds the setup
  now in `init`.
- Going cold: take `scnView.snapshot()`, set it as the contents of a plain layer under
  the view, then do what `LockScreenContentView.detach()` does (stop playing, clear the
  scene, remove the view, drop the `SpinScene`). The still costs about 30 MB.
- Going warm: create the view, present the scene without a fade, apply the current
  input unanimated, and remove the still after the second rendered frame
  (`SCNSceneRendererDelegate.renderer(_:didRenderScene:atTime:)`).
- Timing: 5 s after entering Away, 60 s after entering Covered. Cancel if the state
  goes back to live first.
- While cold the host builds nothing and applies nothing. `handleChange()` must return
  before `present` or `scene(for:)`, or the next playback event rebuilds the scene.
  The current scene kind and input are read fresh when the host warms up.

Acceptance: measure the warm-up from uncover to the second frame. If it is over 1 s in
a release build, keep the `SpinScene` alive while cold and release only the view, then
measure the footprint again.

Lock and unlock need care. On lock the host goes cold while the overlay builds its own
view, so only one full-screen view is alive at a time. On unlock the overlay fades out
over the host's still, and the host warms up underneath.

### Step 4. Render only while something moves

Owner: app-shell, Core rule. Saving: all render cost while music is paused or stopped
and Spin is visible. Visual cost: film grain stops moving while idle (After Hours
0.12, Turntable 0.04). Low Power Mode already freezes it the same way.

Today `SpinRenderState.decide` pauses only for the Low Power policy or a hidden window,
so a paused record is rendered 60 times a second.

- `SpinRenderState.decide` gains `spinning` (from `SceneInput.isSpinning`) and
  `animating` (true until a deadline). Paused becomes
  `(policyPaused || !windowVisible || !(spinning || animating)) && !transitioning`.
- `SpinSceneHostView.handleChange()` sets the deadline to now plus
  `RenderPolicy.settleTime` (2.5 s, in Core) whenever the new `SceneInput` differs from
  the last one in anything but `progress`, on `present`, and on a viewport change. It
  unpauses before it applies, and a one-shot timer re-evaluates the state at the
  deadline.
- Applies stay animated while idle. `shouldAnimateApply(policyPaused:)` does not change.
- The 1 s progress timer exists only in row 5 of §3. Invalidate it otherwise.
- `LockScreenContentView.handleChange()` (line 182 of `LockScreenOverlay.swift`) sets
  `isPlaying = true` on every change. Give it the same rule through `SpinRenderState`,
  always with `policyPaused: false`: §9.7 keeps the rooms live on the lock screen in
  Low Power Mode. The lock clock is its own view with its own timer, so it does not
  need scene frames.

Tests: `decide` for spinning, settled idle, idle inside the deadline, and idle during a
transition. Check with the snapshot tool's `--paused --from-playing --time 2.5` that the
picture at 2.5 s equals the unanimated one.

### Step 5. Make the lock screen still cheap and rare

Owner: app-shell. Saving: a multi-second CPU and GPU burst and a transient of several
hundred MB per album change, which today run even while the desktop is covered. An
earlier sample showed the `spin.lockscreen` queue inside `SCNRenderer.snapshot` for a
whole 3 s window, with the Metal compiler busy for most of it. Visual cost: after an
album change, the still can lag by up to 20 s. It shows only through the password hole,
and only when art sits behind that hole.

The still cannot be rendered at lock time. macOS captures the desktop picture when the
screen locks (§9.7), so a render that starts on `com.apple.screenIsLocked` misses that
capture. The still stays rendered ahead, and gets cheaper and less frequent:

- Step 2 removes the texture regeneration from every still.
- `LockScreenStillPlan.debounce`: 1.5 s becomes 20 s, so skipping through tracks
  renders once. Flush a pending render at once on the signals that often come before a
  lock: `com.apple.screensaver.didstart`, `NSWorkspace.screensDidSleepNotification`
  and `NSWorkspace.willSleepNotification`.
- `LockScreenCoordinator` subscribes `syncStill()` to settings, `store.$artwork`,
  `store.$recents` and the playback status with duplicates removed, not to every
  `env.changes` event. The status is needed because `LockScreenSceneBuilder.input`
  goes through `SceneInput.make`: with Hide Artwork When Paused on, a pause changes
  the cover in the key (commit e0754f1).
- `LockScreenStillRenderer.renderScene`: keep a fresh `SCNRenderer` per render, clear
  `renderer.scene` before returning, and keep everything inside the existing
  autorelease pool, so the full-size targets are transient. Then time three renders in
  a row. If the second and third still spend more than 0.3 s compiling shaders, keep
  one renderer on the queue and release it 30 s after the last render.
- Optional, after measuring how often stills still render: skip cover-only changes when
  no art is behind the hole. After a render, project the bounds of the sleeve, label
  and stack with `renderer.projectPoint` and compare with
  `LockScreenGeometry.maskRect(in:blended:)` grown by `maskFeather`. Store the answer
  per scene, framing and size, and leave `artworkID` and `recentIDs` out of the key
  when it is false. This needs `TurntableRig` to expose its art nodes (turntable).

### Step 6. 30 frames per second in Wallpaper mode

Owner: Core rule (`RenderPolicy`), app-shell. Saving: about half of the remaining render
CPU and GPU while visible and playing. Visual cost: small. The label turns 6.7 degrees
per frame at 30 fps against 3.3 at 60.

- `RenderPolicy.preferredFramesPerSecond(lowPower:wallpaper:framing:animating:)`:
  Low Power 30; Wallpaper 30 for Wide and Mid; 60 while `animating`; Window and
  Floating 60 as today.
- Close framing in Wallpaper mode stays at 60 until someone looks at the label at 30
  and at 40 on the 120 Hz panel and accepts one of them. The label is large in Close,
  so this is the one place where the step could be seen.
- `SpinRenderState.decide` passes the new inputs through.

### Step 7. Lock overlay: stop for a sleeping display, drop the power watch

Owner: app-shell. Saving: the whole overlay render cost while the Mac is locked with the
display off, which today runs at 60 fps on AC with App Nap held off. Visual cost: 30
instead of 60 fps on AC while locked.

- `LockScreenCoordinator`: on `screensDidSleepNotification` pause the overlay view and
  end the `beginActivity` token; on `screensDidWakeNotification` resume both.
- `LockScreenPolicy.framesPerSecond`: use the Wallpaper rule of step 6 on AC and on
  battery. The rate then no longer depends on the power source, so `startPowerWatch`,
  `stopPowerWatch`, `refreshPower`, `readPower`, the 30 s `pollTimer` and
  `LockScreenPower.onACPower` can go.
- Confirm with `footprint` before lock, while locked and after unlock that `detach()`
  returns the overlay's memory.

### Step 8. Fewer wake-ups

Owner: Core (`AppEnvironment`), app-shell, playback, overlay. Saving: about 2 % CPU
(the Spotify script queue was in 25 of 1232 samples) and nearly every timer wake-up in
the covered state. Visual cost: none.

- `AppEnvironment`: add `settingsChanges` (settings and power only).
  `SpinWindowController.start()` and `CleanDesktopCoordinator.start()` subscribe to it
  instead of `changes`, and so does `LockScreenCoordinator.evaluate()`. Both
  `reconfigure()` and `settingsChanged()` read only `env.settings`. This also fixes
  a real bug: `CleanDesktopCoordinator.settingsChanged()` cancels its pending apply on
  every playback event, so a change can be starved while music plays.
- `SpotifyBridge`: keep the 1 s poll while `presence.isObserved` is true. That keeps
  F4 and F7 as written. When it is false, poll every 10 s and keep the existing
  `PlaybackStateChanged` trigger, so track changes still arrive at once. Poll
  immediately when `isObserved` turns true. Give the timers a tolerance of a tenth of
  their interval. `PlaybackCoordinator` passes the flag in. `StandalonePlayer`'s 1 s
  tick follows the same flag.
- `OverlayProgressBar`: replace `TimelineView(.periodic(from:by:))` with
  `.animation(minimumInterval: 0.5, paused:)`, paused when the snapshot is not playing
  or `isObserved` is false.
- Host and lock overlay progress timers: tolerance 0.1 s.

### Step 9. Cheaper frames

Owner: listening-room, after-hours, app-shell (debug switch). Saving: unknown until
measured; the target is the 371 of 535 on-CPU render samples that are node passes and
encoder setup. Visual cost: none for a, b and c. Item d is conditional.

a. Measure first. Add a hidden default `debug.showStats` that sets
   `scnView.showsStatistics`. Record draw calls and triangles per scene and framing.
b. Share material objects inside one scene build (same name, maps and tiling give the
   same `SCNMaterial`), then `flattenedClone()` the static groups: wall and skirting,
   console, each speaker, books, plant, prints, curtains. Never flatten the rig. Check
   that nothing finds a flattened child by name.
c. `castsShadow = false` on nodes that cannot shadow anything visible: floor, rug,
   skirting. The wall keeps its shadow because the window opening makes the light
   patch.
d. Shadow maps: fill light 2048 to 1024 (its shadow has alpha 0.4 and radius 9; the
   16 MB region is in the histogram). Sun 4096 to 2048 and sample count 12 to 8 only if
   the Wide and Close snapshots show no visible change in the mullion shadows. The
   sun's memory saving is unconfirmed, so its gain may be GPU time only.

### Step 10. Small trims

Owner: playback. Saving: about 15 MB. Visual cost: none.

- `ArtworkLoader`: `memory.countLimit` 16 to 8 and a `totalCostLimit` of 16 MB with the
  image's byte size as cost. Use `URLSessionConfiguration.ephemeral`, because the
  loader keeps its own disk cache and the default session stores every cover twice.

## 5. Rejected or deferred

| Proposal | Decision | Reason |
|----------|----------|--------|
| MSAA 4x to 2x or none | Rejected | No MSAA-sized allocation exists in the process, so the memory saving is unproven, and thin edges (tonearm, speaker grille) get worse. |
| HDR off, ambient occlusion off, smaller bloom | Rejected | Visible change to the look: clipped highlights, lost contact shadows. |
| Render at 0.7 scale in Wallpaper mode | Deferred, off by default | The only lever that gets the visible state near 400 MB (about 160 MB less) and cuts GPU fill by about 45 %. It softens record grooves and cover text on a 254 ppi panel. If the user wants it: hidden default `debug.wallpaperRenderScale`, and a spike first, because `SCNView` has no supported scale factor on macOS. |
| Render the lock still only when the screen locks | Rejected | Too late for the capture macOS takes at lock. |
| Share one scene between host, overlay and still | Rejected | The still renders off-main; §3.3 is main thread only. |
| Hide the view (`isHidden`) or clear the scene as soon as it is covered | Rejected | Blank wallpaper under the translucent menu bar and Dock, and during Mission Control. Step 3 does it behind a still. |
| Keep all scenes alive to avoid shader compiles | Rejected | Two sets of shadow maps and targets; rebuilds are cheap after step 2. |
| Spotify poll every 5 s while visible | Rejected | Breaks F7 (bar within 1 s) to save about 2 %. Adopted only when nobody is watching. |
| Covers and built-in covers at 512 px | Rejected | Spotify covers are already 640. In Close framing the sleeve is far larger than that on screen, so smaller built-ins would show. |
| Shadow sample count 4 to 6 | Rejected | §8.1 sets 8 as the floor. |
| Fill light and city light without shadows | Rejected | Visible loss of soft contact shadows for a GPU-only gain. |
| One-channel roughness maps, textures held as `MTLTexture` | Deferred | 20 to 40 MB, with a colour-space risk that changes the look if wrong. Becomes plan B of step 2 if needed. |
| JPEG stills, half-size stills | Rejected | Not needed once stills are rare; a soft still shows inside the password hole. |
| Fewer threads, one shared queue | Rejected | The idle workers cost no CPU. |

## 6. What not to change

- The look: materials, map sizes, light intensities, camera settings, HDR, bloom,
  ambient occlusion, depth of field, grain, 4x MSAA, native resolution.
- `RigMetrics`, the geometry, and the rule that motion uses `SCNAction` (§8.1).
- `SceneInput.make` and the rule that app rules live in Core (§3.3).
- Main thread only for Core, store, settings and live scenes.
- No third-party dependencies, no asset files.
- The Spotify scripts, the rule never to launch Spotify, and the 1 s poll while
  someone is watching.
- The SkyLight window, its levels, the hole geometry and the mask.
- `OriginalWallpaperStore` and the restore logic. Clean Desktop behaviour.
- Window levels and collection behaviours of the four window modes.
- The Low Power rule: the two rooms pause, the Turntable scene runs at 30 fps.
- The snapshot tool's defaults. It is the visual gate for this plan.
- The running app: do not kill it to measure. Quit it from its menu so the wallpaper
  and desktop settings are restored.

## 7. Memory budget

All numbers are for one 3456x2234 display in Wallpaper mode with the Listening Room.
"Now" is the 12 h process. The other columns are estimates until step 0 and the first
measurements replace them.

| Category | Now | Visible, after the plan | Cold (covered 60 s, or away) |
|----------|-----|-------------------------|------------------------------|
| CG Raster Data | 842 | 60 to 90: one room set 28, turntable statics about 15, covers 15 to 30 | 90 to 120 (the same, plus the 30 MB still) |
| Unmapped graphics (render targets, shadow maps, textures) | 513 | 280 to 340 if the 176 MB of purgeable regions belong to dead scenes, up to 500 if not | 0 to 40 |
| IOSurface (drawables) | 90 | 90 (60 if `maximumDrawableCount = 2` causes no pacing problem; try it) | 0 |
| IOAccelerator | 51 | 30 to 50 | 0 to 10 |
| Malloc | 137 | 60 to 100 | 50 to 80 |
| Everything else | 33 | 30 | 30 |
| Total | 1666 | 550 to 700 | 170 to 280 |

Why the visible state does not reach 400 MB: the drawables and the render targets
identified in §2 alone are about 370 MB at this panel size, and they scale with pixels,
not with anything this plan changes. Only a lower render resolution or 8-bit targets
would move them, and both are visible. If the first measurement after step 2 shows the
visible state above 650 MB, identify the 44 purgeable regions before doing anything
else.

Pass and fail lines: cold 250 MB or less; visible 650 MB or less; growth over the soak
of §8 under 20 MB; CG Raster Data flat within 10 MB over the soak.

## 8. Measurement protocol

Build and launch the same way every time:

```
swift build -c release && swift test
scripts/bundle.sh
open build/Spin.app
PID=$(pgrep -x Spin)
```

Quit the old instance from its menu first. Use the same Spotify album for every run.
Wait 60 s after reaching a scenario, then record:

```
top -l 7 -s 5 -pid $PID -stats pid,cpu,idlew,mem,threads     # ignore the first line
footprint $PID | head -14
vmmap -summary $PID | grep -E "CG raster|IOSurface|IOAccelerator|owned unmapped|TOTAL"
leaks $PID | grep -c "ROOT LEAK"
sample $PID 5 -file /tmp/spin-$SCENARIO.txt                  # only when CPU is above target
```

Scenarios, all in Wallpaper mode unless stated:

| # | Scenario | Pass |
|---|----------|------|
| S1 | Playing, a window covers everything below the menu bar, measured after 90 s | CPU under 1 %, footprint 250 MB or less |
| S2 | Playing, desktop visible, Mid framing | CPU under 15 %, footprint 650 MB or less, 30 fps |
| S3 | Paused in Spotify, desktop visible | CPU under 1 % from 3 s after the pause |
| S4 | Display asleep, music playing | CPU under 1 %, footprint 250 MB or less |
| S5 | Locked, display on, Live Lock Screen on | One live view: footprint near S2, 30 fps |
| S6 | Locked, display asleep | CPU under 1 % |
| S7 | Window mode, focused | 60 fps as before |

Soak, after S2: switch scene 10 times, skip to 20 different albums, lock and unlock 5
times, cover and uncover the desktop 10 times with 70 s covered each. Then repeat S1 and
S2. Pass: both within 20 MB of their first reading, `ROOT LEAK` count not growing with
the number of albums.

Visual gate, before the first step and after every step that touches a scene, a
material or a light:

```
TAG=before        # or the step name
mkdir -p snapshots/$TAG
for s in listeningRoom afterHours turntable; do for f in wide mid close; do
  swift run -c release Spin --snapshot $s --framing $f --size 1728x1117 --out snapshots/$TAG/$s-$f.png
done; done
```

Steps 1, 3, 4, 5, 7, 8 and 10 must leave all nine images identical, apart from film
grain if it turns out to be random between runs. Steps 2 and 9 are compared side by
side at full size, with the label in Close and the window shadows in Wide as the places
to look. On screen, check after step 1 and step 3 that uncovering the desktop never
shows black, and time how long the still stays up.

## 9. Spec amendments

These go into `docs/spec.md` with the step that needs them.

| Section | Now says | Change |
|---------|----------|--------|
| F3, §8.1 | 60 fps at 2560x1600 | Keep as the capability budget. Add: Wallpaper mode shows 30 fps by policy (step 6). |
| §9.6 step 3 | Three render states | Replace with the table in §3 of this plan. Add the visibility monitor and the cold state. |
| §9.6 | Scenes kept in a dictionary | Note that the hidden scene is dropped after the fade and that textures are process-wide. |
| §11, `RenderPolicy` | 60, or 30 in Low Power | New signature and the settle time. |
| §9.7 Matching still | Key is scene, framing and size, "never a track change"; 1.5 s wait | Key includes cover and recents (already true in code); 20 s wait; early flush signals. |
| §9.7 Frame rate | 60 on AC, 30 on battery, 30 s power poll | The Wallpaper rule; no power watch. |
| §9.7 Cost | "Nothing stops Spotify polling on lock or when a window is occluded" | Polling slows to 10 s when no Spin surface is observed; notifications still trigger a poll. |
| §5.2, §5.4 | Light poll every 1 s | Every 1 s while observed, 10 s otherwise. F4 and F7 unchanged. |
| §6.1 | Memory cache of about 16 images | 8 images, 16 MB. |
| §8.1 | Scenes generate their maps | Maps come from `TextureCache` or static storage; a scene build must not create new images. |
| §4.5 | Snapshot tool flags | Add `--soak`. |
| §16 | Steps 18 and 19 | 30 fps on AC while locked; add the covered-desktop check from S1. |

## 10. Open questions

- What the 80.3 MB region and the 44 purgeable 4 MB regions are. Settle it on a fresh
  launch by changing one thing at a time (shadow map size, depth of field, scene).
- Whether Mission Control and Show Desktop change the window bounds that
  `CGWindowListCopyWindowInfo` reports (step 1).
- Whether a fresh `SCNRenderer` recompiles shaders every time (step 5).
- How long a cold start of the view takes in a release build (step 3).
- Whether 30 or 40 fps is acceptable for the label in Close framing (step 6).
