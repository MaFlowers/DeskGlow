# DeskGlow

[简体中文](README.md) · English

A local wallpaper manager for macOS 13 and later. DeskGlow uses SwiftUI, AppKit and AVFoundation to play photos and videos behind your desktop icons. It supports English and Simplified Chinese. No account or online service is required.

[**Download 1.1.0 for Mac**](https://github.com/MaFlowers/DeskGlow/releases/download/v1.1.0/DeskGlow-1.1.0.dmg) · [SHA-256](https://github.com/MaFlowers/DeskGlow/releases/download/v1.1.0/DeskGlow-1.1.0.dmg.sha256) · [Releases](https://github.com/MaFlowers/DeskGlow/releases) · [MIT License](LICENSE)

![DeskGlow library](docs/screenshots/library.png)

## Getting started

1. Open the DMG and drag DeskGlow to Applications. The universal build includes Apple Silicon and Intel code. The Intel build was tested using Rosetta. The screen saver in Extras is optional.
2. Drag in photos, videos or folders. Import copies files to the library. For an external collection, subscribe to its folder in **Settings → Library & Data** to leave the originals in place.
3. Double-click a wallpaper to apply it. Use the arrow keys to navigate, Space to preview and Return to apply. Press Command-F to search.
4. Open **Current** to assign displays, set a rotation interval or pause video on battery power. You can mirror displays, span a photo or set a separate wallpaper and playlist on each screen.
5. If you prefer your previous desktop after quitting, turn off **Keep Desktop Wallpaper on Quit** in General. When enabled, a successful sync leaves a still image or video cover on the desktop.

The release uses an ad-hoc signature and has not been notarized by Apple. macOS may prevent it from opening. You can also build from source using the instructions below.

![Settings in dark mode](docs/screenshots/settings-en.png)

## Library and automation

- Organize media with favorites, colors, ratings, notes, tags and playlists. Preview potential duplicates before removing them.
- Set a schedule, save a multi-display scene or temporarily switch wallpapers for a foreground app.
- Tune playback speed, loop transitions, sound, still frames and image adjustments. Video playback starts muted.
- Use the menu bar, custom hotkeys, Shortcuts or URL actions such as `deskglow://next`.

The default storage directory is `~/Library/Application Support/DeskGlow/`. Configuration exports contain metadata and may include local paths. Back up the media files separately before migrating.

## Build and test

Use a Mac with Swift 5.9 or later, a compatible macOS SDK, Python 3 and the Apple command line tools.

```bash
git clone https://github.com/MaFlowers/DeskGlow.git
cd DeskGlow
CODE_SIGN_IDENTITY=- ./scripts/build-app.sh
open build/DeskGlow.app
```

Run these checks in a macOS graphical session. The integration tests use temporary libraries and a simulated desktop interface.

```bash
./scripts/run-logic-checks.sh
./scripts/run-app-checks.sh
./scripts/check-localizations.py --app build/DeskGlow.app
```

To build and verify the universal disk image, use a toolchain supporting both arm64 and x86_64.

```bash
DESKGLOW_UNIVERSAL=1 CODE_SIGN_IDENTITY=- ./scripts/build-dmg.sh
DESKGLOW_UNIVERSAL=1 ./scripts/check-dmg.sh
```

## Contributing

[Report an issue](https://github.com/MaFlowers/DeskGlow/issues) with the macOS version, chip, display setup and steps to reproduce. Please remove personal information from screenshots and logs. For pull requests, describe the change and include relevant test results.

The source is available under the [MIT License](LICENSE). The system wallpapers visible in the screenshots belong to their respective owners.
