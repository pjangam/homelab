#!/usr/bin/env bash
# Builds the clawlight menu bar app and installs it to ~/Applications. Run ON the
# Mac that will use it (it builds for that Mac's own processor), from the clone:
#   clawlight/menubar/build.sh              build, install, start
#   clawlight/menubar/build.sh --no-start   build and install only
#   clawlight/menubar/build.sh --uninstall  remove the app, its login item,
#                                           settings and log
#
# Needs Apple's Command Line Tools (xcode-select --install), not Xcode, and no
# developer account: an app built here is not a download, so Gatekeeper does not
# ask about it. Re-run after changing main.swift, server-url.sh or the hooks.
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$HOME/Applications/Clawlight.app"
ID="dev.clawlight.menubar"
SETTINGS="$HOME/.claude/settings.json"

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
[ "$(uname)" = Darwin ] || die "run this on a Mac"
stop() {
  pkill -f "$APP/Contents/MacOS/Clawlight" 2>/dev/null || return 0
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "$APP/Contents/MacOS/Clawlight" >/dev/null || return 0; sleep 0.2; done
}

case "${1:-}" in
  --uninstall)
    stop
    [ -x "$APP/Contents/MacOS/Clawlight" ] && "$APP/Contents/MacOS/Clawlight" --unregister
    rm -rf "$APP" "$HOME/Library/Logs/Clawlight.log" \
      "$HOME/Library/WebKit/$ID" "$HOME/Library/Caches/$ID" "$HOME/Library/HTTPStorages/$ID"
    defaults delete "$ID" 2>/dev/null || true
    echo "removed"; exit 0 ;;
  "" | --no-start) ;;
  *) die "unknown argument: $1" ;;
esac

command -v swiftc >/dev/null || die "no Swift compiler: run xcode-select --install"
command -v jq >/dev/null || die "jq not installed (brew install jq)"

# The server addresses come from the hooks, so the app cannot disagree with them.
hook="$(jq -r '.hooks | .. | .command? // empty' "$SETTINGS" 2>/dev/null | grep set-status.sh | head -1 || true)"
[ -n "$hook" ] || die "no clawlight hooks in $SETTINGS - run setup-clawlight-hooks.sh first"

BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT
NEW="$BUILD/Clawlight.app"
mkdir -p "$NEW/Contents/MacOS" "$NEW/Contents/Resources"
swiftc -O -swift-version 5 -o "$NEW/Contents/MacOS/Clawlight" "$HERE/main.swift"
cp "$HERE/../server-url.sh" "$NEW/Contents/Resources/"

PLIST="$NEW/Contents/Info.plist"
cat >"$PLIST" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleName</key><string>Clawlight</string>
  <key>CFBundleExecutable</key><string>Clawlight</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <!-- The LAN address is plain HTTP. -->
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>NSLocalNetworkUsageDescription</key><string>Reads Claude's status from your home server when you are at home.</string>
  <key>ClawlightEnvironment</key><dict/>
</dict></plist>
XML
for name in CLAWLIGHT_SERVER_URL CLAWLIGHT_LAN_URL CLAWLIGHT_HOME_GATEWAY_MAC; do
  value="$(printf '%s' "$hook" | grep -o "$name=[^ ]*" | cut -d= -f2- || true)"
  [ -n "$value" ] && plutil -insert "ClawlightEnvironment.$name" -string "$value" "$PLIST"
done
plutil -lint -s "$PLIST"
codesign --force --sign - "$NEW"

stop
mkdir -p "$HOME/Applications"
rm -rf "$APP"
mv "$NEW" "$APP"
echo "installed $APP"
[ "${1:-}" = --no-start ] || open "$APP"
