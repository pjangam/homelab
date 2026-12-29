#!/usr/bin/env bash
# Add a Samba user with read-write access to a share on xero.
#
# The container rebuilds its users from config.yml on every start, so a user
# added with `docker exec ... smbpasswd` disappears on the next one. This script:
#   1. generates a password and appends SAMBA_PASSWORD_<NAME> to .env
#   2. adds the user to config.yml (auth, and the share's validusers) and passes
#      the password variable through in docker-compose.yml
#   3. recreates the container and checks the new login with smbclient
#   4. prints the password once, for Vaultwarden
#
# Usage: services/samba/add_user.sh <name> [share]    (share: phone-uploads)
#   NO_APPLY=1  edit the files and show the diff, but do not restart samba
#   COMPOSE_FILE / CONFIG_YML / ENV_FILE override the paths (used to test on copies)
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
compose=${COMPOSE_FILE:-$repo/docker-compose.yml}
config=${CONFIG_YML:-$repo/services/samba/config.yml}
envfile=${ENV_FILE:-$repo/.env}
name=${1:?usage: $0 <name> [share]}
share=${2:-phone-uploads}

[[ $name =~ ^[a-z][a-z0-9_]{0,30}$ ]] ||
    { echo "name must be lowercase letters, digits or _, starting with a letter" >&2; exit 1; }
var="SAMBA_PASSWORD_${name^^}"
grep -q "^$var=" "$envfile" && { echo "$var is already in $envfile" >&2; exit 1; }

# Letters and digits only: nothing shell- or yaml-special.
pass=$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 24)

cp "$compose" "$compose.bak"; cp "$config" "$config.bak"
python3 - "$compose" "$config" "$name" "$var" "$share" <<'PY'
import re, sys
compose, config, name, var, share = sys.argv[1:]

c = open(config).read()
if re.search(rf"^  - user: {re.escape(name)}$", c, re.M):
    sys.exit(f"{name} is already in {config}")
uid = max(int(u) for u in re.findall(r"^    uid: (\d+)$", c, re.M)) + 1
last = list(re.finditer(r"^    password: .*\n", c, re.M))[-1].end()
c = (c[:last] + f"  - user: {name}\n    group: smb\n    uid: {uid}\n    gid: 1000\n"
     f"    password: ${{{var}}}\n" + c[last:])
c, n = re.subn(rf"(^  - name: {re.escape(share)}\n(?:    .*\n)*?    validusers: .*)$",
               rf"\1 {name}", c, flags=re.M)
if n != 1:
    sys.exit(f"no share {share!r} with a validusers line in {config}")

t = open(compose).read()
lines = list(re.finditer(r"^      SAMBA_PASSWORD\w*: .*\n", t, re.M))
if not lines:
    sys.exit(f"no SAMBA_PASSWORD line in {compose}")
at = lines[-1].end()
t = t[:at] + f"      {var}: ${{{var}}}\n" + t[at:]
open(config, "w").write(c)
open(compose, "w").write(t)
PY

printf '%s=%s\n' "$var" "$pass" >> "$envfile"
echo "--- changes:"
diff "$compose.bak" "$compose" || true
diff "$config.bak" "$config" || true
rm -f "$compose.bak" "$config.bak"

if [ -n "${NO_APPLY:-}" ]; then
    echo "NO_APPLY set: files edited, samba not restarted."
    exit 0
fi

cd "$repo"
docker compose up -d --force-recreate samba
for _ in $(seq 40); do
    [ "$(docker inspect -f '{{.State.Health.Status}}' samba)" = healthy ] && break; sleep 1
done
docker exec samba pdbedit -L | grep -q "^$name:" ||
    { echo "samba does not list $name - check docker logs samba" >&2; exit 1; }
docker run --rm --network host --entrypoint smbclient crazymax/samba \
    "//127.0.0.1/$share" -U "$name%$pass" -c ls > /dev/null ||
    { echo "login as $name failed" >&2; exit 1; }

echo
echo "Added $name to $share; login checked."
echo "Password (store it in Vaultwarden now - it is also in .env as $var):"
echo "  $pass"
echo "Commit docker-compose.yml and services/samba/config.yml. .env stays out of git."
