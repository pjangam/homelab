#!/bin/bash
# ExecStartPre for spotifyd: keep a copy of its saved Spotify login outside
# the cache, and put it back if the cache lost it.
#
# Why: spotifyd keeps the login in <cache_path>/zeroconf/credentials.json,
# inside the folder librespot's size limiter prunes (it scans all of
# cache_path, oldest file first). With max_cache_size set, it deleted the
# login on 2026-12-07 and xero stayed logged out for four days, hidden from
# Spotify. The audio cache is off since (no_audio_cache = true), so nothing
# prunes now; this covers anything else that empties the cache.
#
# A restored login that Spotify has revoked still fails - then the only fix
# is picking the device once in the Spotify app on the home Wi-Fi.
#   SPOTIFYD_CACHE   cache_path from spotifyd.conf (default ~/.cache/spotifyd)
#   LOGIN_BACKUP     backup folder (default ~/.config/spotifyd/login-backup)
set -u
LIVE="${SPOTIFYD_CACHE:-$HOME/.cache/spotifyd}/zeroconf/credentials.json"
BACKUP="${LOGIN_BACKUP:-$HOME/.config/spotifyd/login-backup}/credentials.json"

if [ -s "$LIVE" ]; then
  # Refresh the backup when the login changed (a new pick in the app).
  if ! cmp -s "$LIVE" "$BACKUP"; then
    mkdir -p "$(dirname "$BACKUP")" && cp -p "$LIVE" "$BACKUP" && chmod 600 "$BACKUP"
    echo "keep_login: backed up the saved login"
  fi
elif [ -s "$BACKUP" ]; then
  mkdir -p "$(dirname "$LIVE")" && cp -p "$BACKUP" "$LIVE"
  echo "keep_login: saved login was missing - restored it from the backup"
else
  echo "keep_login: no saved login and no backup - pick this device once in the Spotify app"
fi
exit 0
