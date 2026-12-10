# Spin

Spin is a small, free macOS app that puts a live 3D turntable on your desktop. It shows whatever the Spotify desktop app is playing. The album cover appears on a sleeve next to the turntable and on the record's label, the record turns while music plays, and the covers you played earlier pile up beside it. Spin has no login and talks to no service of its own. When Spotify is not running, it plays a set of built-in records so the scene is never empty.

Everything is original and generated in code. There are no image, model or sound files in the repository: the scenes, the covers, the textures and the app icon are all drawn at build or run time.

## Requirements

- macOS 14 or later on Apple Silicon.
- Xcode 16 (or its command line tools) with Swift 6.0. The package builds in Swift 5 language mode.
- The Spotify desktop app, if you want to see real tracks. Spin never launches Spotify itself.

There are no third-party dependencies.

## Build and run

For development, run it straight from the package:

```
swift run Spin
```

To build a proper app bundle, run the bundle script from anywhere:

```
scripts/bundle.sh
```

It builds a release binary for arm64, assembles `build/Spin.app`, draws and adds the app icon, signs the bundle and checks it. The last line it prints is the path of the app. Two flags are available:

```
scripts/bundle.sh --run       # open the app after building
scripts/bundle.sh --install   # also copy it to ~/Applications
```

Run the tests with `swift test`.

## What you get

Spin lives in the menu bar and has no Dock icon. In Window mode, closing the window keeps Spin running and "Show Window" brings it back. Pick Display > Window to get a normal window. The menu has these items:

- The current track, then Play/Pause, Next and Previous.
- Display: Wallpaper (the default), Window or Floating, plus the Clean Desktop toggle.
- Scene: Listening Room, After Hours or Turntable.
- Framing: Wide, Mid or Close for the two rooms.
- Floating mode puts the turntable over your wallpaper with no backdrop, with a size choice (Small, Medium, Large) and "Pin Floating to Desktop".
- Hide Artwork When Paused.
- Live Lock Screen: on by default.
- Launch at Login.
- Show Window and Quit Spin.

Spin starts as a live wallpaper, so no window opens at launch. The mouse cannot reach a wallpaper, so use Play/Pause, Next and Previous in the menu.

Hovering over the window shows play, pause, next and previous controls and a progress bar with the track and artist. When Low Power Mode is on, the two rooms stop animating and only follow track changes.

### Clean Desktop

In Wallpaper mode, Clean Desktop (Display menu, on by default) hides your desktop icons and desktop widgets so the live wallpaper looks clean. Your files stay in `~/Desktop`; they are only not drawn. Spin sets Finder's `CreateDesktop` to false and the WindowManager widget-hiding keys to true, and restarts Finder and WindowManager once when a value changes (windows in Finder may flicker). It saves your original values first and puts them back when you leave Wallpaper mode, turn the toggle off, quit Spin, or at the next launch if Spin crashed. Switching modes is debounced by a second.

### Lock screen

Spin shows a live overlay above the lock screen, so it follows the music while you skip songs. It uses the private SkyLight API, so a future macOS update may break it. The overlay never takes keyboard focus or mouse, so the password field works as usual, and it exists only while the screen is locked.

The overlay shows your selected scene and framing across the whole screen, with the title, artist and progress at the lower left. Spin draws its own date and time at the top, in the style of the macOS lock screen, and follows the 12 or 24 hour setting of your Mac. It does this on battery too: it renders at 60 fps on AC power and 30 fps on battery or in Low Power Mode, and checks again when the power state changes while the screen is locked.

The user picture and password field sit in a soft clear hole at the bottom. macOS draws the lock screen from your desktop picture, so while Live Lock Screen is on, Spin sets the desktop picture to a still of the same scene, camera and framing. The hole then blends into the live scene. Spin renders the still at launch and when you change the scene, framing or screen size, and keeps the newest two files in `~/Library/Application Support/Spin/LockScreen/`. It saves your own wallpaper first and puts it back when you turn the feature off, when you quit Spin, and at the next launch if Spin crashed. If your wallpaper is an Aerial, dynamic or other picture that is not a plain image file, Spin does not change it. Spin sets the picture in all display modes. In Wallpaper mode it is hidden behind Spin's own window, so it only shows on the lock screen. Spin can only change the picture of the Space on screen, so other Spaces get the still, and get your wallpaper back, when you visit them while Spin runs.

Panels of other apps on the lock screen, such as the music player of the Isle app, are covered by the overlay, so only Spin shows. Spin still looks for those windows and writes them to the log (subsystem `com.local.spin`, category `lockscreen`). For experiments, hidden defaults can be set with `defaults write`: `debug.lockForeignHoles` (bool) keeps other panels visible, and `debug.lockSpaceLevel` and `debug.lockWindowLevel` (integers) change the level of the overlay.

Turn the feature off with the "Live Lock Screen" item in the menu. Settings from older versions carry over: Off stays off and any other lock screen mode turns it on.

With Spotify closed, Spin cycles through six built-in records with their own covers and plays them in order, so you can try every control without any music.

## Spotify and the Automation prompt

Spin reads the current track from Spotify and sends it play, pause, next and previous commands through Apple events. The first time it does this, macOS asks whether Spin may control Spotify. Choose OK. If you decline, Spin keeps working with the built-in records, and the menu offers "Allow Spotify Access..." which opens the Automation page in System Settings. You can also change the choice there later.

If you run Spin unbundled with `swift run Spin`, macOS attributes the Apple events to the terminal app, so the prompt names your terminal instead of Spin.

### Why the prompt comes back after a rebuild

The bundle script signs the app with an ad-hoc signature by default. An ad-hoc signature identifies the app by a hash of its code, and that hash changes with every build. macOS therefore treats each rebuild as a new app and asks for permission again. There are two ways to deal with that.

1. Clear the stale grants and approve again:

   ```
   tccutil reset AppleEvents com.local.spin
   ```

2. Sign with a stable identity so the grant survives rebuilds. Open Keychain Access, choose Certificate Assistant, then Create a Certificate, pick the "Code Signing" type, and give it a name such as "Spin Local". Then pass that name to the script:

   ```
   SPIN_SIGN_IDENTITY="Spin Local" scripts/bundle.sh
   ```

   The certificate is only for your machine. It is not an Apple Developer ID and does not notarize the app.

## Launch at login

Launch at Login uses the system login item service, which only works for a bundled app. Build with `scripts/bundle.sh`, move or install the app (`--install` puts it in `~/Applications`), and turn the item on from the menu. When Spin runs from `swift run`, the menu item is disabled. If macOS asks for approval, Spin opens the Login Items page in System Settings.

## Snapshot tool

The snapshot tool renders any scene to a PNG without opening a window, which is handy for checking changes to a scene:

```
swift run Spin --snapshot turntable --recents 5 --out turntable.png
```

Scenes are `listeningRoom`, `afterHours` and `turntable`. Other options are `--framing wide|mid|close`, `--transparent`, `--paused`, `--hide-art`, `--progress 0...1`, `--recents 0...5` and `--size WxH`. Without `--out`, the image goes to `./snapshots/`. Use `swift run -c release Spin ...` when you want to judge build times.

## Uninstall

1. Quit Spin from its menu.
2. Turn off Launch at Login in the menu first, or remove Spin under System Settings, General, Login Items.
3. Delete `~/Applications/Spin.app` (or wherever you put it).
4. Optionally remove its saved settings and its Automation grant:

   ```
   defaults delete com.local.spin
   tccutil reset AppleEvents com.local.spin
   ```

Deleting the repository's `build/` folder removes the locally built bundle.
