# Spin

A live 3D turntable for your Mac desktop. It spins the album that is playing in Spotify or Apple Music.

![Spin on the desktop](docs/images/hero.jpg)

Spin is free and open source. It has no account and no login. When nothing is playing, it shows a set of built-in records, so the scene is never empty.

## Download

[Download the latest Spin.dmg from the Releases page](https://github.com/Rrocketter/Spin/releases/latest)

Spin needs a Mac with Apple Silicon (M1 or newer) and macOS 14 Sonoma or later. Intel Macs are not supported.

## Setup

1. Open the downloaded `Spin-1.0.0.dmg`.
2. Drag Spin onto the Applications folder in the window that opens.
3. Open Spin from your Applications folder, not from inside the disk image. macOS shows a message such as "Apple could not verify Spin is free of malware." That is expected: Spin is free and is not signed by a paid Apple developer account. Click Done (the button is called OK on macOS 14).
4. Open System Settings, then Privacy & Security. Scroll down to the Security section. You will see a message that "Spin" was blocked. Click Open Anyway and confirm with your password or Touch ID. You only do this once.
5. Spin starts as your live wallpaper. Look for its icon in the menu bar at the top right of the screen. There is no Dock icon.
6. Play a song in Spotify or Apple Music. The first time, macOS asks if Spin may control that app. Click OK. Spin needs this to read the current song and to press play, pause and skip.

If you clicked Don't Allow by mistake, open System Settings, then Privacy & Security, then Automation. Find Spin in the list and switch on Spotify and Music. The Spin menu also has an "Allow Music Access..." item that opens this page.

To start Spin when you log in, open its menu bar icon and choose Launch at Login.

## What you get

**Live 3D wallpaper.** A real-time 3D scene sits behind your windows, with a turntable, a record and soft lighting.

**Three scenes.** Pick Listening Room (a bright daytime room), After Hours (a dark room with warm lamps) or Turntable (a plain studio). Listening Room and After Hours have Wide, Mid and Close camera framing.

**Album art on the record.** The cover of the current song appears on a sleeve next to the deck and on the record label. The record spins while music plays and stops when you pause. The covers you played earlier pile up beside it.

**Spotify and Apple Music.** Spin follows whichever one is playing. If both play, it uses the one that started last. You can also pin one in the menu under Music Source.

**Live lock screen.** While your Mac is locked, the scene keeps running behind the password field, with the song title and progress. You can turn this off in the menu.

**Clean Desktop.** In wallpaper mode, Spin can hide your desktop icons and widgets so the scene looks clean. Your files stay in the Desktop folder. They are just not drawn.

**Controls.** Play, pause, next and previous are in the menu bar menu. In Window or Floating mode, hover the mouse over Spin to get the same buttons and a progress bar.

**Low CPU use.** Spin stops drawing when windows cover the desktop, when the screen is off and in Low Power Mode.

### Screenshots

| | |
|---|---|
| ![Listening Room](docs/images/listening-room.jpg) | ![After Hours](docs/images/after-hours.jpg) |
| Listening Room | After Hours |
| ![Turntable](docs/images/turntable.jpg) | ![Listening Room, wide](docs/images/listening-room-wide.jpg) |
| Turntable | Listening Room, wide framing |

The screenshots use Spin's built-in records.

## Questions

**Is it free?** Yes. It is open source under the MIT license.

**Does it need my Spotify login?** No. Spin only talks to the Spotify and Music apps already on your Mac. You do not sign in to anything.

**Does it work without Spotify or Apple Music?** Yes. It plays six built-in records so you can try everything.

**How much battery does it use?** A 3D scene is never free, but Spin pauses drawing when it is covered or the screen is off, and it slows down in Low Power Mode. If you notice it on battery, switch Display to Window or quit Spin from the menu.

**How do I move or resize it?** In the menu, Display has Wallpaper, Window and Floating. Floating puts just the turntable over your wallpaper, in Small, Medium or Large.

**My desktop icons are gone.** That is Clean Desktop. Open the Spin menu, choose Display, and turn Clean Desktop off. Spin also restores your icons when you quit it. If Spin is not running and the icons are still missing, paste this into Terminal and press Return:

```
defaults delete com.apple.finder CreateDesktop; killall Finder
```

**My lock screen picture changed.** To make the lock screen blend with the scene, Spin sets your desktop picture to a still of the scene. It saves your own picture first and puts it back when you turn Live Lock Screen off or quit Spin.

**How do I uninstall it?**

1. Open the Spin menu and turn off Launch at Login, then choose Quit Spin.
2. Drag Spin from Applications to the Trash.
3. Optional: to remove its settings, paste this into Terminal: `defaults delete com.local.spin`

## Privacy

Spin has no account, no analytics and no servers of its own. Your listening data stays on your Mac. The only network requests are for album art:

- For Apple Music songs without built-in cover data, Spin asks Apple's iTunes Search service for the cover, using the artist and album name.
- For Spotify, it downloads the cover from Spotify's image servers.

Covers are cached on your Mac in `~/Library/Caches`.

## Good to know

- Spin uses private macOS functions (SkyLight and related window server calls) to draw above the lock screen. Apple does not support this, so a future macOS update may break the lock screen part. The rest of Spin does not depend on it.
- Because of this, Spin cannot be on the Mac App Store.
- Clean Desktop changes two Finder and WindowManager settings and restarts them once. Spin puts the original values back when you turn it off or quit.
- Spin is not affiliated with or endorsed by Spotify or Apple. Spotify and Apple Music are trademarks of their owners.

## For developers

You need Xcode 16 (or its command line tools) with Swift 6.0 and an Apple Silicon Mac. There are no third-party dependencies, and no image or model files: the scenes, covers, textures and the app icon are all drawn in code.

```
swift run Spin             # run from the package
swift test                 # run the tests
scripts/bundle.sh          # build build/Spin.app (add --run or --install)
scripts/make-dmg.sh        # build build/Spin-<version>.dmg
```

`scripts/bundle.sh` signs ad hoc by default. An ad-hoc signature changes with every build, so macOS asks for Automation permission again after a rebuild. Reset it with `tccutil reset AppleEvents com.local.spin`, or sign with a stable local certificate: `SPIN_SIGN_IDENTITY="Spin Local" scripts/bundle.sh`.

To render a scene to a PNG without a window:

```
swift run Spin --snapshot turntable --recents 5 --out turntable.png
```

Scenes are `listeningRoom`, `afterHours` and `turntable`. Other options are `--framing wide|mid|close`, `--transparent`, `--paused`, `--hide-art`, `--progress 0...1`, `--recents 0...5` and `--size WxH`.

The full design is in [docs/spec.md](docs/spec.md) and the performance notes are in [docs/perf-plan.md](docs/perf-plan.md).

The lock screen code is adapted from SkyLightWindow by Lakr Aream (MIT). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Spin itself is under the [MIT license](LICENSE).
