#!/usr/bin/env bash
# Run this ON XERO. Builds spotifyd 0.4.2 for xero (x86_64) with librespot's
# unmerged fix for Web API plays of bare track uris (librespot PR #1875,
# https://github.com/librespot-org/librespot/pull/1875), and leaves the binary in
# projects/spotifyd/build/spotifyd-x86_64-webapi-fix.
#
# Why: HA's Spotify card plays a clicked song as `PUT /me/player/play` with
# `uris: [track]`. Spotify hands the device a context uri `spotify:webapi:<id>`,
# librespot 0.8.0 tries to resolve it, gets 400 and the play fails - HA shows
# "403 Player command failed: Restriction violated". Playlists/albums/Liked Songs
# (context_uri) are unaffected. Seen 2026-11-29.
#
# The patch is the PR's one functional change: treat `spotify:webapi:` like
# `spotify:search:` in ConnectState::valid_resolve_uri, so the tracks are taken
# from the play command's page. Applied to the crates.io librespot-connect 0.8.0
# source via [patch.crates-io]. Drop this build once a spotifyd release ships
# with a librespot that has the fix.
#
# HEAT: a full-core Rust build crashed xero on 2026-09-23 (see
# build_spotifyd_arm64.sh). This one is pinned to ONE core (--cpus=1, -j1) and a
# guard stops the container if the CPU package passes MAX_TEMP (default 85C).
# Takes ~30-60 min.
#
# Features: upstream defaults (ALSA, PulseAudio, MPRIS) - MPRIS is needed by
# white-noise.service (`playerctl -p spotifyd pause`).
#
# Install: install_spotifyd_xero.sh. build/ is gitignored.
set -euo pipefail

MAX_TEMP="${MAX_TEMP:-85}"
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/build"
NAME=spotifyd-webapi-fix-build
mkdir -p "$OUT"

pkg_temp() { sensors 2>/dev/null | awk '/^Package id 0:/ {gsub(/[+°C]/,"",$4); print int($4); exit}'; }

# Temperature guard, runs alongside the build.
(
  while sleep 10; do
    docker inspect "$NAME" >/dev/null 2>&1 || continue
    t=$(pkg_temp); [ -n "$t" ] || continue
    if [ "$t" -ge "$MAX_TEMP" ]; then
      echo "!! CPU package ${t}C >= ${MAX_TEMP}C - stopping the build" >&2
      docker stop "$NAME" >/dev/null
      exit 0
    fi
  done
) &
GUARD=$!
trap 'kill $GUARD 2>/dev/null || true' EXIT

docker run --rm --name "$NAME" --cpus=1 \
  -v "$OUT:/out" \
  -v spotifyd-cargo-registry:/usr/local/cargo/registry \
  -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
  rust:1-trixie bash -euo pipefail -c '
    apt-get update -q
    apt-get install -y -q --no-install-recommends \
      pkg-config libasound2-dev libssl-dev libdbus-1-dev libpulse-dev

    git clone -q --depth 1 --branch v0.4.2 https://github.com/Spotifyd/spotifyd /src
    cd /src
    cargo fetch --locked

    SRC=$(ls -d /usr/local/cargo/registry/src/*/librespot-connect-0.8.0 | head -1)
    cp -r "$SRC" /patched-connect
    F=/patched-connect/src/state/context.rs
    grep -q "uri.is_empty() || uri.starts_with(SEARCH_IDENTIFIER)" "$F" \
      || { echo "patch target not found in $F - librespot changed, re-check PR #1875"; exit 1; }
    sed -i "s/uri.is_empty() || uri.starts_with(SEARCH_IDENTIFIER)/uri.is_empty() || uri.starts_with(SEARCH_IDENTIFIER) || uri.starts_with(\"spotify:webapi:\")/" "$F"
    grep -n "spotify:webapi:" "$F"

    printf "\n[patch.crates-io]\nlibrespot-connect = { path = \"/patched-connect\" }\n" >> Cargo.toml
    cargo build --release -j1

    install -m 755 target/release/spotifyd /out/spotifyd-x86_64-webapi-fix
    chown "$HOST_UID:$HOST_GID" /out/spotifyd-x86_64-webapi-fix
  '

echo
"$OUT/spotifyd-x86_64-webapi-fix" --version
echo "next: projects/spotifyd/install_spotifyd_xero.sh"
