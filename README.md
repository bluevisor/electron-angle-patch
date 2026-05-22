# Electron Angle Patch

A tiny macOS menu-bar app that forces Electron / Chromium apps to launch with
`--use-angle=gl`, and keeps them that way across auto-updates.

Aimed at older Intel Macs running modern macOS via
[OpenCore-Legacy-Patcher](https://github.com/dortania/OpenCore-Legacy-Patcher).
On these machines Electron apps tend to render with visible flickering,
black flashes, or laggy scrolling under the default ANGLE (Metal) backend.
Switching ANGLE to the OpenGL backend fixes it. The catch is that you have
to relaunch every affected app with `--use-angle=gl`, and any auto-update
silently undoes whatever you patched in.

This app does it for you.

Tested on macOS 15.7.7 (Sequoia) via OCLP on a Mac Pro 6,1 (2013).

## How it works

For each Electron app it finds, the original executable is left alone. A small
wrapper script named `<exec>-patch` is dropped into `Contents/MacOS`,
`CFBundleExecutable` is flipped to point at the wrapper, and the original
executable name is stashed in `OriginalCFBundleExecutable` so it can be
restored. The bundle is then ad-hoc re-signed so macOS will actually launch
it, and LaunchServices is refreshed.

The wrapper is one line:

```bash
#!/bin/bash
exec "$(dirname "$0")/<original-exec>" --use-angle=gl "$@"
```

An FSEvents watcher monitors `/Applications`, `~/Applications`, and every
tracked bundle. When an auto-update overwrites a patched app, the watcher
re-patches it. Newly installed Electron apps can also be patched
automatically.

## Features

- Menu-bar UI — toggle individual apps, patch / restore all
- Auto-detects Electron and Chromium-based bundles in `/Applications` and
  `~/Applications`
- Auto-patches new installs (optional)
- Auto-re-patches tracked apps after updates revert them (on by default)
- Launch at login via `SMAppService`
- Reversible — `Restore All` puts every bundle back to its original state

## Requirements

- macOS 14 (Sonoma) or later — built and tested on macOS 15.7.7 via OCLP on
  a Mac Pro 6,1
- Swift 5.9 toolchain (Xcode 15+ or `swift` on PATH)

## Build

```bash
./build.sh              # produces ./ElectronAnglePatch.app
./build.sh --install    # also copies to /Applications and launches it
```

The build script:

1. `swift build -c release`
2. Wraps the binary into `ElectronAnglePatch.app`
3. Renders the app icon via `scripts/render_app_icon.swift`
4. Writes `Info.plist` (sets `LSUIElement` so it's menu-bar only)
5. Ad-hoc codesigns

## Uninstall

1. Open the app, click **Restore All Apps**
2. Quit, then delete `ElectronAnglePatch.app` from `/Applications`

State lives at `~/.local/state/electron-angle-patch/` (just the list of
tracked bundles).

## Project layout

```
Sources/ElectronAnglePatch/
    ElectronAnglePatchApp.swift    SwiftUI app + MenuBarExtra
    AppDelegate.swift              LSUIElement bookkeeping
    AppModel.swift                 ObservableObject, refresh / patch / watch
    MenuView.swift                 Menu-bar dropdown
    SettingsView.swift             Settings window (General + Applications)
    MenuBarIcon.swift              Status-item icon
    ElectronApp.swift              Bundle wrapper / heuristics
    Patcher.swift                  Patch / unpatch / re-sign
    Watcher.swift                  FSEvents wrapper
    State.swift                    Tracked-bundle list on disk
scripts/render_app_icon.swift      Renders AppIcon.icns at build time
legacy/                            Original shell + single-file Swift versions
build.sh                           Build the .app bundle
Package.swift                      SwiftPM manifest
```

## Legacy

`legacy/electron-angle-patch.sh` and `legacy/electron-angle-patch.swift` are
the original CLI implementations of the same patch logic, kept for reference.
The menu-bar app supersedes them.

## License

MIT
