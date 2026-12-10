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

Spin lives in the menu bar and has no Dock icon. Closing its window keeps it running, and "Show Window" brings the window back. The menu has these items:

- The current track, then Play/Pause, Next and Previous.
- Scene: Listening Room, After Hours or Turntable.
- Framing: Wide, Mid or Close for the two rooms.
- Transparent Mode, which floats the turntable over your wallpaper with no backdrop, and a size choice (Small, Medium, Large).
- Pin to Desktop, which turns the scene into a live wallpaper, or pins the transparent turntable to the desktop.
- Hide Artwork When Paused.
- Launch at Login.
- Show Window and Quit Spin.

Hovering over the window shows play, pause, next and previous controls and a progress bar with the track and artist. When Low Power Mode is on, the two rooms stop animating and only follow track changes.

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
