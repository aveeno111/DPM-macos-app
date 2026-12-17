# DPM macOS app

Runs the [DPM](https://dpm.lol) desktop app, which is only released for Windows, as a native Mac app.

DPM is an Electron app, so most of it already works on a Mac. These scripts take DPM's official Windows installer, put its code inside the official macOS version of Electron, and replace the Windows-only parts.

> Unofficial. Not affiliated with or endorsed by DPM or Riot Games. This repository contains only the conversion scripts, not DPM itself: the installer is downloaded from DPM when you build.

## What works

- Sign-in, dashboard and the connection to the League client
- In-game overlay, shown as floating windows above the game (nothing is injected into League)
- Menu bar icon, full-size Dock icon, and the close button quits the app
- A notification when DPM releases a new version

Not supported: DPM features that read the game's screen. Overlay hotkeys and clicks are implemented but have had little testing.

Tested with DPM 1.9.26 on an Apple silicon Mac running macOS 27.2. Intel Macs are untested.

## Install

You need Apple's command line tools and [Homebrew](https://brew.sh):

```bash
xcode-select --install
brew install sevenzip node
```

Put this repository where the Update DPM app looks for it, then run the updater. It downloads, builds, tests and installs `/Applications/DPM.app`:

```bash
gh repo clone aveeno111/DPM-macos-app "$HOME/Library/Application Support/DPM Mac Port"
"$HOME/Library/Application Support/DPM Mac Port/update-dpm-mac.sh"
```

Optionally, create the double-click updater:

```bash
mkdir -p ~/Applications
osacompile -o ~/Applications/"Update DPM.app" "$HOME/Library/Application Support/DPM Mac Port/UpdateDPM.applescript"
```

For overlay hotkeys, turn DPM on in System Settings > Privacy & Security > Input Monitoring. macOS resets this after every install or update.

## Update

| Command | What it does |
| --- | --- |
| `update-dpm-mac.sh` | Installs the newest DPM, if there is one |
| `update-dpm-mac.sh --check` | Only says whether an update is available |
| `update-dpm-mac.sh --force` | Rebuilds and reinstalls the current version |
| `update-dpm-mac.sh --rollback` | Puts back the previous version |

The installed app is replaced only if the download matches DPM's published checksum, every patch applies, and the new build passes a test launch. The last three versions are kept. Installing restarts the Dock to refresh the icon.

If an update is refused because a patch could not be applied, DPM's code has changed and `mac-shims/patch-main.js` needs adjusting. The installed version keeps working.

## Files

| File | Purpose |
| --- | --- |
| `build-dpm-mac.sh` | Turns the Windows installer into `DPM.app` |
| `update-dpm-mac.sh` | Downloads, builds, tests, installs and rolls back |
| `UpdateDPM.applescript` | Source of the double-click updater |
| `mac-shims/patch-main.js` | Changes to DPM's main code |
| `mac-shims/electron-overlay.js`, `native-window.js` | Replacements for the Windows-only modules |
| `mac-shims/mac-window/` | Finds the game window and reads mouse and keyboard state for the overlay |
| `mac-shims/make-icon.swift`, `make-tray.swift` | Generate the Dock and menu bar icons |
| `mac-shims/dock-refresh.py` | Makes the Dock reload DPM's icon |
