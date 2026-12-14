#!/usr/bin/env bash
# Runs rewrite_single_copy.sh on two throwaway pools made from files. Needs root
# for real zfs commands; never touches datapool, the HDD or Immich.
#   sudo services/immich/test_rewrite_single_copy.sh
set -uo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
T=$(mktemp -d /var/tmp/rewrite-test.XXXXXX)
P=rwtest$$ H=rwhdd$$
trap 'zpool destroy -f $P 2>/dev/null; zpool destroy -f $H 2>/dev/null; rm -rf "$T"' EXIT
truncate -s 1G "$T/a" "$T/b"; mkdir "$T/state"
zpool create -o cachefile=none -O mountpoint="$T/p" $P "$T/a" || exit 1
zpool create -o cachefile=none -O mountpoint=none $H "$T/b" || exit 1
export POOL=$P COMPOSE=true PING=true RATE=500m HDD_BACKUP_STATE=$T/state HDD_BACKUP_LOCK=$T/lock
fails=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=1; fi; }
run() { "$HERE/rewrite_single_copy.sh" "$@" >"$T/out" 2>&1; local r=$?; [ $r = "${want:-0}" ] || cat "$T/out"; return $r; }
U=$T/p/immich-upload

zfs create -o copies=2 -o sync=always $P/immich-upload
zfs create -o copies=1 $P/immich-upload/encoded-video
mkdir "$U/library"; head -c 100M /dev/urandom >"$U/library/a.jpg"; echo v >"$U/encoded-video/v.mp4"
zfs snapshot $P/immich-upload@bk-20200101-first
zfs send $P/immich-upload@bk-20200101-first | zfs receive -u $H/immich-upload
echo bk-20200101-first >"$T/state/immich-upload.sent"

run copy; ok "copy" "[ $? = 0 ]"
echo new >"$U/library/b.jpg"; rm "$U/encoded-video/v.mp4"; echo v2 >"$U/encoded-video/v2.mp4"
printf '#!/bin/sh\ncase "$1 $2" in "rename "*/immich-upload-old/encoded-video) exit 1;; esac\nexec %s "$@"\n' "$(command -v zfs)" >"$T/zfs"; chmod +x "$T/zfs"
want=1 PATH=$T:$PATH run switch >/dev/null
ok "a switch can be made to break midway" 'grep -q "^FAILED, putting" "$T/out"'
ok "a switch that breaks midway undoes itself" '[ "$(zfs get -H -o value copies $P/immich-upload)" = 2 ] && [ -f "$U/encoded-video/v2.mp4" ] && ! zfs list $P/immich-upload-old >/dev/null 2>&1'
sleep 1
run switch; ok "switch" "[ $? = 0 ]"
ok "file added after copy is there" '[ "$(cat "$U/library/b.jpg")" = new ]'
ok "encoded-video moved over" '[ "$(cat "$U/encoded-video/v2.mp4")" = v2 ]'
ok "one copy now" '[ "$(zfs get -H -o value copies $P/immich-upload)" = 1 ]'
zpool sync $P
new=$(zfs get -Hp -o value referenced $P/immich-upload) old=$(zfs get -Hp -o value referenced $P/immich-upload-old)
ok "takes about half the space ($((new >> 20))M, was $((old >> 20))M)" "[ $new -lt $((old * 6 / 10)) ]"
want=1 run switch; ok "a second switch is refused" "[ $? = 1 ]"
want=1 run finish; ok "finish refuses before the HDD backup" "[ $? = 1 ]"

run rollback <<<ROLLBACK; ok "rollback" "[ $? = 0 ]"
ok "original back" '[ "$(zfs get -H -o value copies $P/immich-upload)" = 2 ] && [ -f "$U/encoded-video/v2.mp4" ]'
echo c >"$U/library/c.jpg"; ok "and writable" '[ -s "$U/library/c.jpg" ]'
sleep 1; run switch; ok "switch again after rollback" "[ $? = 0 ]"
ok "with the latest file" '[ -s "$U/library/c.jpg" ]'

f=$(zfs get -H -o value homelab:switched $P/immich-upload)
zfs send -c -I @bk-20200101-first "$P/immich-upload@$f" | zfs receive -u $H/immich-upload
ok "HDD backup goes on incrementally" "[ $? = 0 ] && zfs list '$H/immich-upload@$f' >/dev/null"
echo "$f" >"$T/state/immich-upload.sent"
want=1 run finish; ok "finish refuses before a scrub" "[ $? = 1 ]"
echo "$f" >"$T/state/scrubbed"
run finish <<<DELETE; ok "finish" "[ $? = 0 ]"
ok "old dataset gone, photos intact" "! zfs list $P/immich-upload-old >/dev/null 2>&1 && [ \$(stat -c %s '$U/library/a.jpg') = $((100 << 20)) ]"
[ $fails = 0 ] && echo "ALL TESTS PASSED" || echo "SOME TESTS FAILED"
exit $fails
