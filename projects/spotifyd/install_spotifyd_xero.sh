#!/usr/bin/env bash
# Run this ON XERO. Swaps ~/.local/bin/spotifyd for a binary from build/ and
# restarts the systemd --user unit. Keeps the previous binary as
# ~/.local/bin/spotifyd.prev for rollback:
#   install -m 755 ~/.local/bin/spotifyd.prev ~/.local/bin/spotifyd && systemctl --user restart spotifyd
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
NEW="${1:-$HERE/build/spotifyd-x86_64-webapi-fix}"
BIN="$HOME/.local/bin/spotifyd"

"$NEW" --version
[ -f "$BIN.prev" ] || cp -p "$BIN" "$BIN.prev"
install -m 755 "$NEW" "$BIN"
systemctl --user restart spotifyd
sleep 6
systemctl --user is-active spotifyd
journalctl --user -u spotifyd --since "-10s" --no-pager -o cat | tail -5
