#!/bin/bash
# Repackage DPM's Windows installer (DPM-Setup-x64.exe) as a native macOS app.
#
# DPM is an Electron app, so its JavaScript runs unchanged on macOS Electron.
# This script swaps in the official macOS Electron of the same version, drops
# the Windows-only native binaries, and stubs the in-game overlay addon.
#
# Usage: ./build-dpm-mac.sh [path/to/DPM-Setup-x64.exe] [output-dir]
# Needs: 7zz (brew install sevenzip), node/npx (brew install node)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
INSTALLER="$(cd "$(dirname "${1:-$HOME/Downloads/DPM-Setup-x64.exe}")" && pwd)/$(basename "${1:-$HOME/Downloads/DPM-Setup-x64.exe}")"
OUT="${2:-$HERE}"
ARCH="$(uname -m)"; [ "$ARCH" = "x86_64" ] && ARCH="x64"
WORK="$(mktemp -d -t dpm-mac)"
trap 'rm -rf "$WORK"' EXIT

for tool in 7zz npx node; do
  command -v "$tool" >/dev/null || { echo "Missing $tool. Install with: brew install sevenzip node"; exit 1; }
done
command -v swiftc >/dev/null || { echo "Missing swiftc. Install with: xcode-select --install"; exit 1; }

echo "==> Unpacking installer"
mkdir -p "$WORK/nsis" "$WORK/win"
7zz x -y -o"$WORK/nsis" "$INSTALLER" >/dev/null
7zz x -y -o"$WORK/win" "$WORK/nsis/\$PLUGINSDIR/app-64.7z" >/dev/null

echo "==> Unpacking app.asar"
npx --yes @electron/asar@3 extract "$WORK/win/resources/app.asar" "$WORK/app"
# Files electron-builder left outside the asar (native modules) go back in place.
if [ -d "$WORK/win/resources/app.asar.unpacked" ]; then
  ditto "$WORK/win/resources/app.asar.unpacked" "$WORK/app"
fi

VERSION="$(node -p "require(process.argv[1]).version" "$WORK/app/package.json")"
ELECTRON="$(node -p "require(process.argv[1]).devDependencies.electron.replace(/^[^0-9]*/,'')" "$WORK/app/package.json")"
echo "    DPM $VERSION, Electron $ELECTRON, macOS $ARCH"

echo "==> Downloading Electron $ELECTRON for macOS"
ZIP="electron-v$ELECTRON-darwin-$ARCH.zip"
BASE="https://github.com/electron/electron/releases/download/v$ELECTRON"
CACHE="$HOME/Library/Caches/dpm-mac-build"; mkdir -p "$CACHE"
if [ ! -f "$CACHE/$ZIP" ]; then
  curl -fL $([ -t 2 ] && echo --progress-bar || echo -sS) -o "$CACHE/$ZIP.part" "$BASE/$ZIP"
  mv "$CACHE/$ZIP.part" "$CACHE/$ZIP"
fi
curl -fsSL -o "$WORK/SHASUMS256.txt" "$BASE/SHASUMS256.txt"
EXPECTED="$(grep " \*\?$ZIP\$" "$WORK/SHASUMS256.txt" | awk '{print $1}')"
ACTUAL="$(shasum -a 256 "$CACHE/$ZIP" | awk '{print $1}')"
[ -n "$EXPECTED" ] && [ "$EXPECTED" = "$ACTUAL" ] || { echo "Checksum mismatch for $ZIP"; rm -f "$CACHE/$ZIP"; exit 1; }
echo "    checksum OK"
mkdir -p "$WORK/electron"
ditto -x -k "$CACHE/$ZIP" "$WORK/electron"

echo "==> Adapting the app for macOS"
B="$WORK/app/.vite/build"
# Windows-only binaries: they can't load on macOS, and the app already skips them.
find "$WORK/app" \( -name '*.node' -o -name '*.dll' -o -name '*.exe' \) -delete
cp "$HERE/mac-shims/electron-overlay.js" "$B/electron-overlay/index.js"
cp "$HERE/mac-shims/native-window.js" "$B/native-window/index.js"
mkdir -p "$B/mac-window"
cp "$HERE/mac-shims/mac-window/"*.js "$B/mac-window/"
node "$HERE/mac-shims/patch-main.js" "$B/main.js"

echo "==> Menu bar icon"
swiftc -O -o "$WORK/make-tray" "$HERE/mac-shims/make-tray.swift" 2>/dev/null
"$WORK/make-tray" "$B/assets/icons/png/512x512.png" "$B/assets/icons/mac"

echo "==> Building the overlay window helper"
swiftc -O -o "$WORK/dpm-mac-window" "$HERE/mac-shims/mac-window/helper.swift"

APP="$WORK/DPM.app"
mv "$WORK/electron/Electron.app" "$APP"
RES="$APP/Contents/Resources"
rm -f "$RES/default_app.asar"

echo "==> Icon (full-bleed, macOS rounded-square template)"
ICONSET="$WORK/dpm.iconset"; mkdir -p "$ICONSET"
swiftc -O -o "$WORK/make-icon" "$HERE/mac-shims/make-icon.swift" 2>/dev/null
SRC="$WORK/dpm-1024.png"
"$WORK/make-icon" "$B/assets/icons/png/512x512.png" "$SRC" 30 256
for s in 16 32 128 256 512; do
  sips -z $s $s "$SRC" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s*2)); sips -z $d $d "$SRC" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$RES/dpm.icns"
rm -f "$RES/electron.icns"
# DPM sets its own Dock icon at startup (patched to assets/icons/mac/icon.png).
# Ship the full-bleed icon there, or macOS draws the running app's icon in a
# grey frame (this Electron build targets an older macOS SDK).
mkdir -p "$WORK/app/assets/icons/mac"
cp "$SRC" "$WORK/app/assets/icons/mac/icon.png"
cp "$RES/dpm.icns" "$B/assets/icons/mac/icon.icns"

echo "==> Packing the app"
npx --yes @electron/asar@3 pack "$WORK/app" "$RES/app.asar"
cp "$WORK/dpm-mac-window" "$RES/dpm-mac-window"

echo "==> Info.plist"
PL="$APP/Contents/Info.plist"
# setkey <plist> <key> <string value>: set it, or add it if missing
setkey() { /usr/libexec/PlistBuddy -c "Set :$2 $3" "$1" 2>/dev/null || /usr/libexec/PlistBuddy -c "Add :$2 string $3" "$1"; }
mv "$APP/Contents/MacOS/Electron" "$APP/Contents/MacOS/DPM"
setkey "$PL" CFBundleExecutable DPM
setkey "$PL" CFBundleName DPM
setkey "$PL" CFBundleDisplayName DPM
setkey "$PL" CFBundleIdentifier lol.dpm.desktop.mac-port
setkey "$PL" CFBundleIconFile dpm.icns
setkey "$PL" CFBundleShortVersionString "$VERSION"
# Unique build number per build: macOS and the Dock cache icons per app
# identity, so identical builds could bring back an old (framed) icon.
setkey "$PL" CFBundleVersion "$(date +%Y%m%d%H%M%S)"
setkey "$PL" LSApplicationCategoryType public.app-category.games
/usr/libexec/PlistBuddy -c "Delete :ElectronAsarIntegrity" "$PL" 2>/dev/null || true
# Rename the helper apps too, so Activity Monitor shows "DPM Helper".
for h in "$APP/Contents/Frameworks/Electron Helper"*.app; do
  n="$(basename "$h" .app)"; nn="${n/Electron/DPM}"
  kind="$(echo "${n#Electron Helper}" | tr -d ' ()' | tr 'A-Z' 'a-z')"   # "", gpu, plugin, renderer
  mv "$h/Contents/MacOS/$n" "$h/Contents/MacOS/$nn"
  setkey "$h/Contents/Info.plist" CFBundleExecutable "$nn"
  setkey "$h/Contents/Info.plist" CFBundleName "$nn"
  setkey "$h/Contents/Info.plist" CFBundleIdentifier "lol.dpm.desktop.mac-port.helper${kind:+.$kind}"
  mv "$h" "$(dirname "$h")/$nn.app"
done

# Electron's archive dates every file 1 Jan 1980; give the app real dates
# (also part of how macOS recognises a changed app and its icon).
find "$APP" -exec touch -h {} +

# macOS frames ("icon jail") the icons of apps built for an older macOS,
# both in the Dock and while the app runs. Electron is built for an older SDK,
# so mark DPM's main program as built for this Mac's macOS, like the user's
# other apps. Only the recorded SDK number changes, not the code.
OSV="$(sw_vers -productVersion | cut -d. -f1-2)"
MINOS="$(otool -l "$APP/Contents/MacOS/DPM" | awk '/LC_BUILD_VERSION/{f=1} f&&/minos/{print $2; exit}')"
echo "==> Marking DPM as built for macOS $OSV (keeps its icon full-bleed)"
xcrun vtool -set-build-version macos "${MINOS:-12.0}" "$OSV" -replace -output "$APP/Contents/MacOS/DPM.sdk" "$APP/Contents/MacOS/DPM"
mv "$APP/Contents/MacOS/DPM.sdk" "$APP/Contents/MacOS/DPM"
chmod +x "$APP/Contents/MacOS/DPM"
setkey "$APP/Contents/Info.plist" DTSDKName "macosx$OSV"
setkey "$APP/Contents/Info.plist" DTPlatformVersion "$OSV"

echo "==> Signing (ad-hoc, for this Mac)"
xattr -cr "$APP"
codesign --force --deep --sign - "$APP" 2>&1 | grep -v 'replacing existing signature' || true
codesign --verify --deep "$APP"

rm -rf "$OUT/DPM.app"
ditto "$APP" "$OUT/DPM.app"
echo "==> Done: $OUT/DPM.app (DPM $VERSION)"
