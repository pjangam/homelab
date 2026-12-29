#!/usr/bin/env bash
# Restore drill: pulls the newest Vaultwarden and Home Assistant backups from
# Dropbox, restores them into a scratch folder and checks they really work.
#
#   ./projects/certs-backup/restore_drill.sh            # both
#   ./projects/certs-backup/restore_drill.sh vaultwarden
#   ./projects/certs-backup/restore_drill.sh homeassistant
#
# Run it from a real terminal: it asks for two different secrets.
#   - BACKUP_PASSPHRASE            (Vaultwarden, GPG)
#   - HA's backup encryption key   (HA UI: Settings > System > Backups)
#
# Never touches production:
#   - reads Dropbox only; never opens vw-data/ or HOMEASSISTANT_CONFIG/
#   - the restored copies boot in throwaway containers with --network none, so
#     the second HA cannot reach MQTT, devices or the cloud
#   - decrypted data lives in a mode-700 folder under /tmp (RAM on xero) and is
#     deleted on exit
#
# DRILL_SOURCE_DIR=<dir> uses <dir>/vaultwarden and <dir>/homeassistant instead
# of Dropbox (test_restore_drill.sh does this with fake backups).
set -uo pipefail
umask 077

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VW_IMAGE="vaultwarden/server:latest"
HA_IMAGE="ghcr.io/home-assistant/home-assistant:stable"
RESULT_LOG="${DRILL_LOG:-$ROOT/restore-drill.log}"
WHAT="${1:-both}"
case "$WHAT" in both|vaultwarden|homeassistant) ;; *) echo "usage: $0 [vaultwarden|homeassistant]"; exit 2 ;; esac

WORK="$(mktemp -d "${TMPDIR:-/tmp}/restore-drill.XXXXXX")"
VW_NAME="restore-drill-vw-$$"
HA_NAME="restore-drill-ha-$$"
FAILS=0

cleanup() {
  docker rm -f "$VW_NAME" "$HA_NAME" >/dev/null 2>&1
  # The containers write as root, so root (in a container) has to delete it.
  docker run --rm --pull never --network none --entrypoint sh -v "$WORK:/w" "$HA_IMAGE" \
    -c 'find /w -mindepth 1 -delete' >/dev/null 2>&1
  rmdir "$WORK" 2>/dev/null || echo "WARNING: decrypted data left in $WORK - delete it by hand"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

say()  { echo "$*" | tee -a "$RESULT_LOG"; }
pass() { say "  PASS  $*"; }
fail() { say "  FAIL  $*"; FAILS=$((FAILS + 1)); }
info() { say "        $*"; }

# fetch <vaultwarden|homeassistant> <glob>: newest matching backup -> $WORK/dl
# Both name schemes sort by date only within one HA version, so sort by mtime.
fetch() {
  local src="backup:$1" newest
  [[ -n "${DRILL_SOURCE_DIR:-}" ]] && src="$DRILL_SOURCE_DIR/$1"
  newest="$(rclone lsf "$src" --files-only --include "/$2" --format tp --separator ';' | sort | tail -1)"
  [[ -n "$newest" ]] || return 1
  FETCHED_TIME="${newest%%;*}"
  FETCHED="$WORK/dl/${newest#*;}"
  mkdir -p "$WORK/dl"
  rclone copyto "$src/${newest#*;}" "$FETCHED"
}

drill_vaultwarden() {
  say "== Vaultwarden"
  fetch vaultwarden 'vaultwarden_*.tar.gz.gpg' || { fail "download"; return; }
  pass "downloaded $(basename "$FETCHED") (uploaded copy from $FETCHED_TIME)"

  local try pw ok=
  mkdir "$WORK/vw"
  for try in 1 2 3; do
    read -rsp "BACKUP_PASSPHRASE (Vaultwarden backup): " pw || break; echo
    if gpg --batch --quiet --pinentry-mode loopback --no-symkey-cache --passphrase-fd 3 \
         --output "$WORK/vw.tar.gz" --yes --decrypt "$FETCHED" 3< <(printf '%s' "$pw") 2>"$WORK/gpg.err"; then
      ok=1; break
    fi
    echo "  could not decrypt: $(tail -1 "$WORK/gpg.err")"
  done
  unset pw
  [[ -n "$ok" ]] || { fail "decrypt"; return; }
  pass "decrypted"
  tar -xzf "$WORK/vw.tar.gz" -C "$WORK/vw" || { fail "unpack"; return; }
  pass "unpacked"
  [[ -s "$WORK/vw/vw-data/rsa_key.pem" ]] && pass "rsa_key.pem present" || fail "rsa_key.pem missing"

  # Counts only - never names or contents.
  if python3 -I - "$WORK/vw/vw-data/db.sqlite3" > "$WORK/vw.out" 2>&1 <<'PY'
import sqlite3, sys, os
if not os.path.exists(sys.argv[1]): sys.exit("no db.sqlite3")
c = sqlite3.connect(sys.argv[1])
q = lambda s: c.execute(s).fetchone()[0]
r = q("pragma integrity_check")
print("integrity_check:", r)
print("users", q("select count(*) from users"), "| vault items", q("select count(*) from ciphers"),
      "| folders", q("select count(*) from folders"), "| attachments", q("select count(*) from attachments"))
print("newest item change:", q("select max(updated_at) from ciphers"))
sys.exit(0 if r == "ok" and q("select count(*) from users") else 1)
PY
  then pass "database intact, has users"; else fail "database check"; fi
  while IFS= read -r l; do info "$l"; done < "$WORK/vw.out"

  docker run -d --pull never --network none --name "$VW_NAME" -e SIGNUPS_ALLOWED=false \
    -v "$WORK/vw/vw-data:/data" "$VW_IMAGE" >/dev/null || { fail "container start"; return; }
  local i
  for i in $(seq 30); do
    docker exec "$VW_NAME" curl -fsS http://localhost:80/alive >/dev/null 2>&1 && break
    sleep 1
  done
  if docker exec "$VW_NAME" curl -fsS http://localhost:80/alive >/dev/null 2>&1; then
    pass "Vaultwarden boots on the restored data and answers /alive"
  else
    fail "Vaultwarden did not come up"
    docker logs "$VW_NAME" 2>&1 | tail -15 >> "$RESULT_LOG"
  fi
  docker rm -f "$VW_NAME" >/dev/null
}

drill_homeassistant() {
  say "== Home Assistant"
  fetch homeassistant '*.tar' || { fail "download"; return; }
  pass "downloaded $(basename "$FETCHED") (uploaded copy from $FETCHED_TIME)"

  local try pw ok=
  mkdir "$WORK/ha"
  for try in 1 2 3; do
    read -rsp "HA backup encryption key (NOT the backup passphrase): " pw || break; echo
    # HA's own restore code, so this is the path a real recovery takes. The key
    # goes in on stdin; unpacking happens in a tmpfs, not the image layer.
    if printf '%s' "$pw" | docker run --rm -i --pull never --network none --tmpfs /tmp \
         -v "$WORK/ha:/config" -v "$FETCHED:/backup.tar:ro" --entrypoint python3 "$HA_IMAGE" -c '
import sys
from pathlib import Path
from homeassistant.backup_restore import RestoreBackupFileContent, _extract_backup
_extract_backup(Path("/config"), RestoreBackupFileContent(Path("/backup.tar"), sys.stdin.read().strip(), False, True, True))
' 2>"$WORK/ha.err"; then ok=1; break; fi
    echo "  could not restore: $(tail -1 "$WORK/ha.err")"
  done
  unset pw
  [[ -n "$ok" ]] || { fail "decrypt/restore: $(tail -1 "$WORK/ha.err")"; return; }
  pass "decrypted and restored with HA's own restore code"

  if docker run --rm -i --pull never --network none -v "$WORK/ha:/config" --entrypoint python3 "$HA_IMAGE" - \
       > "$WORK/ha.out" 2>&1 <<'PY'
import json, os, sqlite3, sys, time
bad = 0
for f in ("configuration.yaml", "secrets.yaml", "automations.yaml", ".storage/auth", ".storage/core.config_entries"):
    if not os.path.exists("/config/" + f): print("missing:", f); bad = 1
n = 0
for d, _, fs in os.walk("/config/.storage"):
    for f in fs:
        # HA writes .storage via tmpXXXXXXXX files; an empty one is a leftover
        # of an interrupted write (one from 2026-09-11 is in every backup).
        if f.startswith("tmp") and os.path.getsize(os.path.join(d, f)) == 0:
            print("ignored empty leftover temp file:", f); continue
        n += 1
        try: json.load(open(os.path.join(d, f)))
        except Exception as e: print("bad JSON:", f, type(e).__name__); bad = 1
print(".storage files parsed:", n)
for f, k in (("core.config_entries", "entries"), ("core.device_registry", "devices"), ("core.entity_registry", "entities")):
    try: print(k + ":", len(json.load(open("/config/.storage/" + f))["data"][k]))
    except Exception as e: print("unreadable:", f, type(e).__name__); bad = 1
c = sqlite3.connect("/config/home-assistant_v2.db")
r = c.execute("pragma integrity_check").fetchone()[0]
print("recorder integrity_check:", r)
t = c.execute("select max(last_updated_ts) from states").fetchone()[0]
print("newest recorded state (UTC):", time.strftime("%Y-%m-%d %H:%M", time.gmtime(t)) if t else None)
sys.exit(bad or r != "ok")
PY
  then pass "config files, .storage and recorder database intact"; else fail "content check"; fi
  while IFS= read -r l; do info "$l"; done < "$WORK/ha.out"

  # Not privileged, no dbus, no network: it can boot but cannot act on anything.
  # configuration.yaml names folders that docker-compose.yml mounts from outside
  # /config, so they are not in the backup; HA refuses to start without them.
  # Add any new one here (empty is enough).
  docker run -d --pull never --network none --name "$HA_NAME" \
    --tmpfs /voice_clips --tmpfs /voice_recordings -v "$WORK/ha:/config" "$HA_IMAGE" >/dev/null \
    || { fail "container start"; return; }
  echo "  booting the restored HA (up to 5 min)..."
  local i up=
  for i in $(seq 300); do
    if docker exec "$HA_NAME" curl -fsS -o /dev/null http://localhost:8123/manifest.json 2>/dev/null; then up=1; break; fi
    sleep 1
  done
  # Let startup finish: done when the log has been quiet for 6s, 20s at most.
  local size=-1 quiet=0
  for i in $(seq 10); do
    sleep 2
    docker logs "$HA_NAME" > "$WORK/ha.log" 2>&1
    if [[ "$(stat -c %s "$WORK/ha.log")" == "$size" ]]; then quiet=$((quiet + 1)); else quiet=0; fi
    size="$(stat -c %s "$WORK/ha.log")"
    [[ $quiet -ge 3 ]] && break
  done
  if [[ -z "$up" ]]; then
    fail "HA web server did not come up"; tail -15 "$WORK/ha.log" >> "$RESULT_LOG"
  elif grep -qi 'recovery mode' "$WORK/ha.log"; then
    fail "HA fell back to recovery mode"; grep -i -B3 -A3 'recovery mode' "$WORK/ha.log" | head -20 >> "$RESULT_LOG"
  else
    pass "HA boots on the restored config and serves its web UI"
  fi
  info "errors logged while offline (network ones are expected): $(grep -c ' ERROR ' "$WORK/ha.log")"
  docker rm -f "$HA_NAME" >/dev/null
}

: > "$RESULT_LOG"
say "Restore drill $(date '+%Y-%m-%d %H:%M')"
[[ "$WHAT" == homeassistant ]] || drill_vaultwarden
[[ "$WHAT" == vaultwarden ]] || drill_homeassistant
say "== $([[ $FAILS -eq 0 ]] && echo 'ALL PASSED' || echo "$FAILS FAILED")"
echo "Result saved to $RESULT_LOG (no secrets in it)."
exit $((FAILS > 0))
