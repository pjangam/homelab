#!/usr/bin/env bash
# Test services/samba/config.yml in a throwaway container: scratch folders,
# made-up passwords, 127.0.0.1:1445. Touches neither the live samba container
# nor the real shares. Run it after editing config.yml or before an upgrade.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); IMG=${SAMBA_IMAGE:-crazymax/samba:latest}; N=samba-test
T=$(mktemp -d); trap 'docker rm -fv $N >/dev/null 2>&1; rm -rf "$T"' EXIT
mkdir -p "$T"/{share,albums,documents,c}; chmod 755 "$T"
# Same entrypoint as docker-compose.yml: keep the two in step.
docker run -d --name $N --tmpfs /data --entrypoint sh -p 127.0.0.1:1445:445 -e CONFIG_FILE=/config/config.yml \
  -e SAMBA_WIDE_LINKS=no -e SAMBA_HOSTS_ALLOW="127.0.0.0/8 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 100.64.0.0/10" \
  -e SAMBA_USER=phoneupload -e SAMBA_PASSWORD=testA1 -e SAMBA_PASSWORD_BHAKTI=testB2 \
  -v "$HERE:/config:ro" -v "$T/share:/share" -v "$T/albums:/albums" -v "$T/documents:/documents" "$IMG" \
  -c 'mkdir -p /data/lib/private && exec /init' >/dev/null || exit 1
healthy() { for _ in $(seq 35); do [ "$(docker inspect -f '{{.State.Health.Status}}' $N)" = healthy ] && return; sleep 2; done; return 1; }
bad=0
healthy || { echo "FAIL not healthy after first start"; bad=1; }
# A restart (every reboot) empties the /data tmpfs; everything below runs after one.
docker restart $N >/dev/null
healthy || { echo "FAIL not healthy after a restart"; bad=1; }
smb() { docker run --rm --network host -v "$T/c:/c" --entrypoint smbclient "${CLIENT_IMAGE:-$IMG}" -p 1445 "//127.0.0.1/$1" -U "$2" -c "$3" 2>&1; }
ok()  { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; bad=1; fi; }
P=phoneupload%testA1 B=bhakti%testB2
head -c 3000000 /dev/urandom > "$T/c/a.bin"; F='IMG 01 é.mov'
for s in share:phone-uploads albums:albums documents:documents; do
  smb "${s#*:}" $P 'put /c/a.bin "clip one.bin"; mkdir d; rename "clip one.bin" "d/clip two.bin"; get "d/clip two.bin" /c/back.bin' >/dev/null
  ok "${s#*:}: write, rename, read back" "$(sha256sum < "$T/c/back.bin")" "$(sha256sum < "$T/c/a.bin")"; rm -f "$T/c/back.bin"
  ok "${s#*:}: owner and mode" "$(stat -c '%u:%g %a' "$T/${s%:*}/d/clip two.bin")" "1000:1000 664"
done
smb documents $B 'put /c/a.bin b.bin' >/dev/null; ok "bhakti writes, file owned by 1000" "$(stat -c %u "$T/documents/b.bin")" 1000
smb documents $B 'del b.bin' >/dev/null; ok "delete goes to .deleted" "$(ls "$T/documents/.deleted")$(ls "$T/documents")" "b.bind"
ok "bhakti refused on albums" "$(smb albums $B ls | grep -oE 'NT_STATUS_[A-Z_]+' | head -1)" NT_STATUS_ACCESS_DENIED
ok "wrong password refused" "$(smb documents bhakti%nope ls | grep -oE 'NT_STATUS_[A-Z_]+' | head -1)" NT_STATUS_LOGON_FAILURE
ok "unknown user refused" "$(smb documents nobody%x ls | grep -oE 'NT_STATUS_[A-Z_]+' | head -1)" NT_STATUS_LOGON_FAILURE
r=$(smb documents % ls); grep -q NT_STATUS <<<"$r"; ok "no login refused" $? 0
echo secret > "$T/outside"; ln -s /etc/passwd "$T/documents/link"
r=$(smb documents $P 'get link /c/leak'); [ -s "$T/c/leak" ]; ok "link out of the share not followed" $? 1
echo x > "$T/share/$F"; smb phone-uploads $P 'ls' | grep 'IMG 01 é.mov' >/dev/null; ok "space and accent in a name listed" $? 0
r=$(docker exec $N testparm -s 2>/dev/null); grep -q '100.64.0.0/10' <<<"$r"; ok "tailnet allowed" $? 0
r=$(docker logs $N 2>&1); grep -qE 'testA1|testB2' <<<"$r"; ok "no password in the log" $? 1
exit $bad
