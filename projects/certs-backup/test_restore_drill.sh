#!/usr/bin/env bash
# Runs restore_drill.sh against fake backups (known passwords, no Dropbox):
# good secrets must pass, a wrong passphrase and a corrupt database must fail.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
HA_IMAGE="ghcr.io/home-assistant/home-assistant:stable"
T="$(mktemp -d "${TMPDIR:-/tmp}/restore-drill-test.XXXXXX")"
trap 'docker rm -f "drill-test-seed-$$" >/dev/null 2>&1 || true
      docker run --rm --pull never --network none --entrypoint sh -v "$T:/w" "$HA_IMAGE" -c "find /w -mindepth 1 -delete"; rmdir "$T"' EXIT
mkdir -p "$T/src/vaultwarden" "$T/src/homeassistant" "$T/vw/vw-data"

# A real, empty Vaultwarden database with one fake user in it.
docker run -d --pull never --network none --name "drill-test-seed-$$" -v "$T/vw/vw-data:/data" vaultwarden/server:latest >/dev/null
for _ in $(seq 30); do docker exec "drill-test-seed-$$" curl -fsS http://localhost:80/alive >/dev/null 2>&1 && break; sleep 1; done
docker stop "drill-test-seed-$$" >/dev/null
docker run --rm -i --pull never --network none -v "$T:/w" --entrypoint python3 "$HA_IMAGE" - "$(id -u)" <<'PY'
import io, json, os, sqlite3, sys, tarfile, time
from pathlib import Path
import securetar
c = sqlite3.connect("/w/vw/vw-data/db.sqlite3")
cols = [(r[1], r[2].upper()) for r in c.execute("pragma table_info(users)") if r[3] and r[4] is None]
val = lambda t: 0 if "INT" in t or "BOOL" in t else (b"x" if "BLOB" in t else "2026-01-01 00:00:00")
c.execute(f"insert into users ({','.join(n for n, _ in cols)}) values ({','.join('?' * len(cols))})", [val(t) for _, t in cols])
c.commit(); c.close()

d = Path("/w/ha/data"); (d / ".storage").mkdir(parents=True)
(d / "configuration.yaml").write_text(
    "default_config:\nhomeassistant:\n  media_dirs:\n    local: /media\n    voice_clips: /voice_clips\n"
    "assist_pipeline:\n  debug_recording_dir: /voice_recordings\n")
(d / ".storage/tmpabcd1234").touch()
(d / "secrets.yaml").write_text("a: b\n"); (d / "automations.yaml").write_text("[]\n")
(d / ".storage/auth").write_text(json.dumps({"version": 1, "minor_version": 1, "key": "auth", "data": {
    "users": [], "groups": [], "credentials": [], "refresh_tokens": []}}))
for f, k, v, m in (("core.config_entries", "entries", 1, 5), ("core.device_registry", "devices", 1, 1), ("core.entity_registry", "entities", 1, 1)):
    data = {k: []}
    if k != "entries": data["deleted_" + k] = []
    (d / ".storage" / f).write_text(json.dumps({"version": v, "minor_version": m, "key": f, "data": data}))
s = sqlite3.connect(d / "home-assistant_v2.db"); s.execute("create table states (last_updated_ts float)")
s.execute("insert into states values (?)", (time.time(),)); s.commit(); s.close()
from homeassistant.const import __version__
with securetar.SecureTarArchive(Path("/w/src/homeassistant/fake.tar"), "w", create_version=3, password="ha-key") as a:
    meta = json.dumps({"compressed": True, "homeassistant": {"version": __version__}}).encode()
    ti = tarfile.TarInfo("./backup.json"); ti.size = len(meta); a.tar.addfile(ti, io.BytesIO(meta))
    with a.create_tar("./homeassistant.tar.gz", gzip=True) as t: t.add("/w/ha/data", arcname="data")
for p, ds, fs in os.walk("/w"):
    for x in [p] + [os.path.join(p, y) for y in ds + fs]: os.chown(x, int(sys.argv[1]), -1)
PY
pack() { mkdir -p "$1/vaultwarden"
         tar -czC "$T/vw" vw-data | gpg --batch --yes --symmetric --cipher-algo AES256 --pinentry-mode loopback \
           --passphrase vw-pass --output "$1/vaultwarden/vaultwarden_20260101_020000.tar.gz.gpg"; }
pack "$T/src"
printf 'garbage' | dd of="$T/vw/vw-data/db.sqlite3" bs=1 conv=notrunc 2>/dev/null
pack "$T/corrupt"

expect() { # expect <id> <exit code> <label> <source dir> <stdin> <drill args...>
  local id=$1 want=$2 label=$3 src=$4 input=$5 got=0; shift 5
  printf '%b' "$input" | DRILL_SOURCE_DIR="$src" DRILL_LOG="$T/$id.log" "$HERE/restore_drill.sh" "$@" > "$T/$id.out" 2>&1 || got=$?
  if [[ $got == "$want" ]]; then echo "ok   - $label"; else echo "FAIL - $label (exit $got, wanted $want)"; cat "$T/$id.out"; return 1; fi
}
# Independent cases, so they run at the same time.
pids=()
expect good-vw 0 "good passphrase restores Vaultwarden" "$T/src"     'vw-pass\n'     vaultwarden   & pids+=($!)
expect good-ha 0 "good key restores HA"                 "$T/src"     'ha-key\n'      homeassistant & pids+=($!)
expect bad-vw  1 "wrong Vaultwarden passphrase"         "$T/src"     'no\nno\nno\n' vaultwarden   & pids+=($!)
expect bad-ha  1 "wrong HA key"                         "$T/src"     'no\nno\nno\n' homeassistant & pids+=($!)
expect corrupt 1 "corrupt Vaultwarden database"         "$T/corrupt" 'vw-pass\n'     vaultwarden   & pids+=($!)
bad=0; for p in "${pids[@]}"; do wait "$p" || bad=1; done
# Each failure must be for the right reason.
grep -q 'FAIL  decrypt' "$T/bad-vw.log" && grep -q 'FAIL  decrypt' "$T/bad-ha.log" \
  && grep -q 'FAIL  database check' "$T/corrupt.log" || { echo "FAIL - a case failed for the wrong reason"; bad=1; }
[[ $bad == 0 ]] && echo "all good"
exit $bad
