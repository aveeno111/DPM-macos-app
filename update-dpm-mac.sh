#!/bin/bash
# Safely update the Mac version of DPM.
#
#   update-dpm-mac.sh            install the newest DPM if there is one
#   update-dpm-mac.sh --check    only say whether an update is available
#   update-dpm-mac.sh --force    rebuild and reinstall even if up to date
#   update-dpm-mac.sh --rollback put back the version you had before the last update
#
# Your installed DPM is only replaced when ALL of this succeeds:
#   1. the installer downloads from DPM's release feed and matches its SHA-512
#   2. every Mac patch applies (a changed DPM is never installed half-patched)
#   3. a test launch of the new build (with its own empty data folder) starts
#      cleanly: overlay library loads, window opens, no fatal errors
# Otherwise nothing changes. The replaced version is kept for --rollback.
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"

HERE="$(cd "$(dirname "$0")" && pwd)"
APP="/Applications/DPM.app"
FEED="https://app.dpm.lol/releases/nsis/win32/x64"
BACKUPS="$HERE/backups.noindex"   # .noindex: keep Spotlight/LaunchServices from treating backups as "DPM"
CACHE="$HOME/Library/Caches/dpm-mac-build"
BUNDLE_ID="lol.dpm.desktop.mac-port"
MODE="${1:-}"

say() { echo "$@"; }
fail() { echo "✗ $*" >&2; echo "Your installed DPM was not changed." >&2; exit 1; }

installed_version() { plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist" 2>/dev/null || echo "0"; }
newer() { node -e 'const [a,b]=process.argv.slice(1).map(v=>v.split(".").map(Number));for(let i=0;i<Math.max(a.length,b.length);i++){if((a[i]||0)!==(b[i]||0))process.exit((a[i]||0)>(b[i]||0)?0:1)}process.exit(1)' "$1" "$2"; }
in_game() { pgrep -f "LeagueofLegends.app/Contents/MacOS/LeagueofLegends" >/dev/null; }
dpm_running() { pgrep -f "/Applications/DPM.app/Contents/MacOS/DPM$" >/dev/null; }

LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# Make macOS and the Dock forget stale copies and re-read DPM's icon.
# (Updates move bundles around and test-launch copies; otherwise the Dock can
# keep a cached, grey-framed icon.)
refresh_icon() {
  local b
  for b in "$BACKUPS"/DPM-*.app; do [ -d "$b" ] && { "$LSR" -u "$b" >/dev/null 2>&1 || true; }; done
  "$LSR" -f "$APP" >/dev/null 2>&1 || true
  touch "$APP" || true
  local tmp; tmp="$(mktemp -d -t dpm-dock)"
  if defaults export com.apple.dock "$tmp/dock.plist" 2>/dev/null &&
     [ "$(python3 -I "$HERE/mac-shims/dock-refresh.py" "$tmp/dock.plist" "$tmp/new.plist" "file:///Applications/DPM.app/")" != "0" ]; then
    defaults import com.apple.dock "$tmp/new.plist" || true
  fi
  rm -rf "$tmp"
  rm -f "$(getconf DARWIN_USER_CACHE_DIR)com.apple.dock.iconcache" || true
  killall Dock 2>/dev/null || true
}

quit_dpm() {
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  for _ in $(seq 1 15); do dpm_running || return 0; sleep 1; done
  pkill -f "/Applications/DPM.app/Contents/MacOS/DPM$" || true; sleep 2
}

swap_in() {  # swap_in <new app> : replace /Applications/DPM.app, keeping the old one
  local new="$1" was_running=0 old
  if in_game; then fail "A League game is running. Run this again after your game."; fi
  dpm_running && was_running=1
  [ $was_running = 1 ] && { say "==> Quitting DPM"; quit_dpm; }
  mkdir -p "$BACKUPS"
  if [ -d "$APP" ]; then
    old="$BACKUPS/DPM-$(installed_version)-$(date +%Y%m%d-%H%M%S).app"
    mv "$APP" "$old"
    say "    previous version kept: $(basename "$old")"
  fi
  ditto "$new" "$APP"
  codesign --verify --deep "$APP" || { rm -rf "$APP"; [ -n "${old:-}" ] && mv "$old" "$APP"; fail "Signature check failed after install; restored the previous version."; }
  # keep the 3 most recent backups
  ls -1dt "$BACKUPS"/DPM-*.app 2>/dev/null | tail -n +4 | while read -r d; do rm -rf "$d"; done
  refresh_icon || echo "    (couldn't refresh the Dock icon; it updates after a restart)"
  [ $was_running = 1 ] && open "$APP"
  return 0
}

# ---------- rollback ----------
if [ "$MODE" = "--rollback" ]; then
  last="$(ls -1dt "$BACKUPS"/DPM-*.app 2>/dev/null | head -1 || true)"
  [ -n "$last" ] || fail "No previous version to roll back to."
  say "==> Rolling back to $(basename "$last")"
  tmp="$(mktemp -d -t dpm-rollback)"; mv "$last" "$tmp/DPM.app"
  swap_in "$tmp/DPM.app"; rm -rf "$tmp"
  say "✓ Rolled back. DPM $(installed_version) is installed."
  say "  Turn DPM back on under System Settings > Privacy & Security > Input Monitoring for overlay hotkeys."
  exit 0
fi

# ---------- what's the latest version? ----------
say "==> Checking DPM's release feed"
YML="$(curl -fsSL --max-time 30 "$FEED/latest.yml")" || fail "Couldn't reach DPM's release feed."
field() { printf '%s\n' "$YML" | sed -nE "s/^$1:[[:space:]]*['\"]?([^'\"]+)['\"]?[[:space:]]*$/\1/p" | head -1; }
LATEST="$(field version)"; FILE="$(field path)"; SHA="$(field sha512)"
[ -n "$LATEST" ] && [ -n "$FILE" ] && [ -n "$SHA" ] || fail "DPM's release feed looks different than expected."
CURRENT="$(installed_version)"
say "    installed: $CURRENT   latest: $LATEST"

if [ "$MODE" = "--check" ]; then
  if newer "$LATEST" "$CURRENT"; then say "Update available: DPM $LATEST"; else say "Up to date."; fi
  exit 0
fi
if ! newer "$LATEST" "$CURRENT" && [ "$MODE" != "--force" ]; then
  say "✓ DPM $CURRENT is already the latest version."; exit 0
fi

# ---------- download + verify ----------
mkdir -p "$CACHE"
INSTALLER="$CACHE/$FILE"
if [ ! -f "$INSTALLER" ] || [ "$(openssl dgst -sha512 -binary "$INSTALLER" | base64 | tr -d '\n')" != "$SHA" ]; then
  say "==> Downloading $FILE"
  curl -fL $([ -t 2 ] && echo --progress-bar || echo -sS) --max-time 900 -o "$INSTALLER.part" "$FEED/$FILE" || fail "Download failed."
  mv "$INSTALLER.part" "$INSTALLER"
fi
[ "$(openssl dgst -sha512 -binary "$INSTALLER" | base64 | tr -d '\n')" = "$SHA" ] \
  || { rm -f "$INSTALLER"; fail "The downloaded installer doesn't match DPM's published checksum."; }
say "    installer verified (SHA-512 matches DPM's feed)"

# ---------- build (strict) ----------
STAGE="$(mktemp -d -t dpm-update)"
cleanup() { local rc=$? a; set +e; for a in "$STAGE/DPM.app" "$STAGE/DPM.app/Contents/Frameworks/"*.app; do "$LSR" -u "$a" >/dev/null 2>&1; done; rm -rf "$STAGE"; exit $rc; }
trap cleanup EXIT
say "==> Building the Mac version of DPM $LATEST"
DPM_STRICT=1 "$HERE/build-dpm-mac.sh" "$INSTALLER" "$STAGE" > "$STAGE/build.log" 2>&1 \
  || { tail -15 "$STAGE/build.log" >&2; fail "The build failed (DPM's code may have changed in a way the Mac patches don't cover yet)."; }
grep -E '✓|!' "$STAGE/build.log" | sed 's/^/  /'
NEW="$STAGE/DPM.app"
[ "$(plutil -extract CFBundleShortVersionString raw "$NEW/Contents/Info.plist")" = "$LATEST" ] || fail "Built app has the wrong version."

# ---------- test ----------
say "==> Testing the new build (a test DPM window may appear for a few seconds)"
ASAR="$NEW/Contents/Resources/app.asar/.vite/build"
ELECTRON_RUN_AS_NODE=1 DPM_NO_PERMISSION_PROMPT=1 DPM_MAC_WINDOW_HELPER="$NEW/Contents/Resources/dpm-mac-window" "$NEW/Contents/MacOS/DPM" -e '
  const b = process.argv[1];
  const ov = require(b + "/electron-overlay/index.js");
  const nw = require(b + "/native-window/index.js");
  for (const f of ["getTopWindows","getLCUCredentials","injectProcess","start","addWindow"])
    if (typeof ov[f] !== "function") throw new Error("overlay stand-in missing " + f);
  if (!nw.available) throw new Error("Mac window module not available: " + nw.loadError);
  if (!Array.isArray(ov.getTopWindows())) throw new Error("getTopWindows broken");
  setTimeout(() => process.exit(0), 300);
' "$ASAR" > "$STAGE/modules.log" 2>&1 || { cat "$STAGE/modules.log" >&2; fail "Mac overlay modules failed their test."; }
say "    ✓ Mac overlay modules load"

UD="$STAGE/test-user-data"
DPM_NO_PERMISSION_PROMPT=1 "$NEW/Contents/MacOS/DPM" --user-data-dir="$UD" > "$STAGE/launch.log" 2>&1 &
TP=$!
ok=0
for _ in $(seq 1 40); do
  sleep 1
  kill -0 $TP 2>/dev/null || break
  if grep -q 'NATIVE-LIB\] ✓' "$STAGE/launch.log" && grep -q 'WINDOW\] ✓ BrowserWindow created' "$STAGE/launch.log"; then
    sleep 5; ok=1; break
  fi
done
alive=0; kill -0 $TP 2>/dev/null && alive=1
kill $TP 2>/dev/null || true; sleep 2; kill -9 $TP 2>/dev/null || true
if [ $ok != 1 ] || [ $alive != 1 ] || grep -qE 'Unhandled Rejection|\[CRITICAL\]|Failed to load native library|Uncaught' "$STAGE/launch.log"; then
  grep -vE 'League client request' "$STAGE/launch.log" | tail -15 >&2
  fail "The new build didn't start cleanly in the test launch."
fi
say "    ✓ test launch started cleanly"

# ---------- install ----------
say "==> Installing DPM $LATEST"
swap_in "$NEW"
say "✓ DPM $LATEST is installed."
say "  Turn DPM back on under System Settings > Privacy & Security > Input Monitoring for overlay hotkeys."
say "  Something wrong? Run: update-dpm-mac.sh --rollback"
