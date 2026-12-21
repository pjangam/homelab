#!/usr/bin/env bash
# Moves Immich's database from Postgres 14 to 19 with upstream's -upgrade image
# (https://immich.app/blog/v4-migration). Needs Immich v4 running first.
#
#   services/immich/upgrade_pg.sh --check    # preflight only, changes nothing
#   services/immich/upgrade_pg.sh run        # snapshot, upgrade, start Immich
#   services/immich/upgrade_pg.sh finish     # after a spot-check: plain image, delete 14.bak
#   services/immich/upgrade_pg.sh rollback   # back to Postgres 14 from @pre-pg19
#
# What the -upgrade image does (read from its major-upgrade.sh, 2026-12-21):
#   - our volume is still mounted at the pre-18 path /var/lib/postgresql/data, so
#     the new cluster goes in a subfolder: /datapool/immich-db/19
#   - it starts the old cluster, DROPs the vchord/pgvecto.rs extensions in it
#     (Immich v4 recreates them and rebuilds the vector indexes on start), runs
#     pg_upgrade (copy_file_range: block cloning, fast on this pool), then moves
#     the old cluster's files into /datapool/immich-db/14.bak
#   - so 14.bak is NOT a clean rollback (extensions dropped): @pre-pg19 is.
# The compose volume line does not change. The plain 19 image keeps using
# data/19 by itself (its entrypoint checks for that layout).
#
# Rollback copies files back out of the snapshot instead of `zfs rollback -r`:
# -r would destroy the newer @bk-* snapshots projects/hdd-backup sends from.
#
# Run from a real terminal: the snapshot and 14.bak need sudo.
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
cd "$repo"

ds=datapool/immich-db
mnt=/datapool/immich-db
snap=pre-pg19
img14=ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0@sha256:bcf63357191b76a916ae5eb93464d65c07511da41e3bf7a8416db519b40b1c23
imgup=ghcr.io/immich-app/postgres:19-vectorchord1.5.0-upgrade@sha256:2f889bba4bae8f4dea738d6211339cd062a9ff59793d8eeafc820e2874c4d5ed
# Upstream's v4.0.0 docker-compose.yml pins this digest.
img19=ghcr.io/immich-app/postgres:19-vectorchord1.5.0@sha256:863f1c5e9c787db7f8f3e3317eec2207d64d56e4798ef66b5cc7462f11e5cef4

mode=${1:---check}
U=$(sed -n 's/^DB_USERNAME=//p' .env)
D=$(sed -n 's/^DB_DATABASE_NAME=//p' .env)
ver=$(sed -n 's/^IMMICH_VERSION=//p' .env)

say() { printf '%s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$@" >&2; exit 1; }

compose_image() { sed -n 's/^    image: \(ghcr\.io\/immich-app\/postgres:.*\)$/\1/p' docker-compose.yml; }
set_image() {
  [[ $(grep -c '^    image: ghcr\.io/immich-app/postgres:' docker-compose.yml) == 1 ]] ||
    die "expected exactly one postgres image line in docker-compose.yml"
  sed -i "s|^    image: ghcr\.io/immich-app/postgres:.*$|    image: $1|" docker-compose.yml
}
set_comment() {
  # Replaces the Postgres 14 comment block above the database image (two lines).
  sed -i "/^    # Ships both pgvecto.rs and VectorChord/,/^    # old pgvecto.rs database on its first start/c\\
    # Postgres 19 since 2026-12 (services/immich/upgrade_pg.sh). The volume stays at\\
    # the pre-18 path below, so the cluster is in /datapool/immich-db/19." docker-compose.yml
}

pg_num() { docker exec immich_postgres psql -U "$U" -d "$D" -tAc 'SHOW server_version_num' 2>/dev/null | tr -d '[:space:]'; }

# Waits until Postgres answers with major $1. Stops on a crash loop.
wait_pg() {
  local want=$1 n st rc
  say "Waiting for Postgres $want to answer (up to 20 min)..."
  for n in $(seq 240); do
    [[ $(pg_num) == "$want"* ]] && { say "Postgres $want is up."; return 0; }
    st=$(docker inspect -f '{{.State.Status}}' immich_postgres 2>/dev/null || echo missing)
    rc=$(docker inspect -f '{{.RestartCount}}' immich_postgres 2>/dev/null || echo 0)
    if [[ $st != running || $rc -gt 0 ]]; then
      docker logs --tail 60 immich_postgres 2>&1 || true
      die "immich_postgres is $st (restarts: $rc). Nothing else was started. Read the log above first:" \
        "'The old cluster failed to start' after 'not properly shut down' is crash recovery over pg_ctl's 60s;" \
        "see Traps in services/immich/README.md. Otherwise: services/immich/upgrade_pg.sh rollback"
    fi
    (( n % 12 == 0 )) && docker logs --since 60s immich_postgres 2>&1 | tail -3
    sleep 5
  done
  docker logs --tail 60 immich_postgres 2>&1 || true
  die "Postgres $want did not answer in 20 minutes"
}

wait_server() {
  local st
  say "Waiting for immich_server to become healthy (up to 15 min; v4 rebuilds the vector indexes)..."
  for _ in $(seq 180); do
    st=$(docker inspect -f '{{.State.Health.Status}}' immich_server 2>/dev/null || echo missing)
    [[ $st == healthy ]] && break
    sleep 5
  done
  say "immich_server: $st"
  docker logs --since 20m immich_server 2>&1 | grep -i -E 'migrat|vector|index|error' | tail -20 || true
  [[ $st == healthy ]]
}

rollback_hint() {
  say "  Roll back: services/immich/upgrade_pg.sh rollback"
}

preflight() {
  local cur num
  cur=$(compose_image)
  num=$(pg_num || true)
  say "Immich:            $ver"
  say "Compose image:     $cur"
  say "Running Postgres:  ${num:-not answering}"
  say "Dataset:           $(zfs list -H -o used,avail $ds | awk '{print $1" used, "$2" free"}')"
  say "Snapshot @$snap:   $(zfs list -H -o name "$ds@$snap" >/dev/null 2>&1 && echo exists || echo none)"
  [[ ${ver#v} =~ ^([0-9]+)\. ]] && (( BASH_REMATCH[1] >= 4 )) ||
    die "Immich is $ver: upgrade to v4 first (services/immich/upgrade.sh). v3 does not know VectorChord 1.5."
  say "== Pulling images"
  docker pull -q "$imgup" >/dev/null && say "  $imgup"
  docker pull -q "$img19" >/dev/null && say "  $img19"
}

case $mode in
  --check)
    preflight
    case $(compose_image) in
      "$img14") say; say "Ready. Next: services/immich/upgrade_pg.sh run" ;;
      "$imgup") say; say "Upgrade image in place. After a spot-check: services/immich/upgrade_pg.sh finish" ;;
      "$img19") say; say "Already on Postgres 19." ;;
      *) say; say "Unknown database image in docker-compose.yml; do it by hand." ;;
    esac
    ;;

  run)
    [[ $(compose_image) == "$img14" ]] || die "docker-compose.yml is not on the Postgres 14 image; see --check"
    zfs list -H "$ds@$snap" >/dev/null 2>&1 && die "$ds@$snap already exists: an earlier attempt? Check, then sudo zfs destroy $ds@$snap"
    preflight
    [[ $(pg_num) == 14* ]] || die "Postgres 14 is not answering; start Immich first"
    say
    say "This stops Immich (server, ML, database), snapshots $ds@$snap, and starts"
    say "the -upgrade image, which upgrades 14 -> 19 in $mnt/19."
    read -rp "Upgrade Postgres 14 -> 19 now? Type yes: " ok
    [[ $ok == yes ]] || { say "Not upgraded."; exit 1; }

    docker compose stop immich-server immich-machine-learning
    docker compose stop -t 180 database   # a clean shutdown: crash recovery outlasts the upgrade's 60s pg_ctl wait
    sudo zfs snapshot "$ds@$snap"
    say "Snapshot $ds@$snap taken."
    set_image "$imgup"
    set_comment
    docker compose up -d database
    wait_pg 19
    say "== Upgrade log:"
    docker logs immich_postgres 2>&1 | grep -E 'Upgrading|Transferring|copy_file_range|Archived|complete|WARN|ERROR|FATAL' || true
    docker compose up -d immich-server immich-machine-learning
    if wait_server; then
      say
      say "Postgres 19 is running. Spot-check: timeline, open a few photos, a smart"
      say "search, the people page, and the phone app. Then:"
      say "  services/immich/upgrade_pg.sh finish"
    else
      say "immich_server is not healthy: read 'docker logs immich_server'."
    fi
    rollback_hint
    ;;

  finish)
    [[ $(compose_image) == "$imgup" ]] || die "docker-compose.yml is not on the -upgrade image; see --check"
    [[ $(pg_num) == 19* ]] || die "Postgres 19 is not answering"
    set_image "$img19"
    docker compose stop -t 180 database
    docker compose up -d database
    wait_pg 19
    docker restart immich_server >/dev/null
    wait_server || die "immich_server is not healthy on the plain image; docker-compose.yml is changed, 14.bak kept"
    if sudo test -d "$mnt/14.bak"; then
      say "Old cluster: $(sudo du -sh "$mnt/14.bak" | cut -f1) in $mnt/14.bak (not a clean rollback; @$snap is)."
      read -rp "Delete $mnt/14.bak? Type yes: " ok
      if [[ $ok == yes ]]; then sudo rm -rf "$mnt/14.bak" && say "Deleted."; else say "Kept."; fi
    fi
    for i in "$imgup" "$img14"; do docker rmi "$i" >/dev/null 2>&1 && say "removed image $i" || true; done
    say
    say "Done. Keep @$snap until the next upgrade.sh run, which deletes it with the other @pre-* snapshots."
    say "Record it in services/immich/README.md and commit docker-compose.yml."
    ;;

  rollback)
    zfs list -H "$ds@$snap" >/dev/null 2>&1 || die "no $ds@$snap to roll back to"
    say "This stops Immich, replaces everything in $mnt with the contents of @$snap"
    say "(Postgres 14 as it was before 'run'), and puts the 14 image back in"
    say "docker-compose.yml. Other snapshots, including hdd-backup's @bk-*, are kept."
    read -rp "Roll back to Postgres 14? Type yes: " ok
    [[ $ok == yes ]] || { say "Not rolled back."; exit 1; }
    docker compose stop immich-server immich-machine-learning
    docker compose stop -t 180 database
    sudo rsync -aHAX --delete "$mnt/.zfs/snapshot/$snap/" "$mnt/"
    set_image "$img14"
    # Put the original comment back.
    sed -i "/^    # Postgres 19 since/,/^    # the pre-18 path below/c\\
    # Ships both pgvecto.rs and VectorChord, so the server can migrate the\\
    # old pgvecto.rs database on its first start." docker-compose.yml
    docker compose up -d database
    wait_pg 14
    docker compose up -d immich-server immich-machine-learning
    wait_server || true
    say "Back on Postgres 14. $ds@$snap is kept; delete it when done: sudo zfs destroy $ds@$snap"
    ;;

  *) sed -n '2,8p' "$0"; exit 1 ;;
esac
