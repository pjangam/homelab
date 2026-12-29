#!/usr/bin/env bash
# Weekly update of the wol Pi's containers. Runs ON XERO (job `pi-containers`,
# projects/jobs-dashboard/jobs.toml): the Pi has 1 GB of RAM, too little to
# spend on a Watchtower of its own.
#
#   update_pi.sh            update what has a newer image
#   update_pi.sh --check    pull and list, change nothing
#
# For each group with a new image: tag the running image rollback/<name>:prev,
# recreate with the group's own script, check it from xero. If the check fails,
# the old image goes back and the run exits 1. Result: ntfy homelab-updates.
set -uo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
PI=pramod@192.168.1.124; IP=192.168.1.124
r() { ssh -o BatchMode=yes -o ConnectTimeout=10 "$PI" "$@"; }

declare -A IMAGE=( [pihole]=pihole/pihole:latest [nebula-sync]=ghcr.io/lovelaze/nebula-sync:latest
  [node-red]=nodered/node-red:latest [node-exporter]=prom/node-exporter:v1 )
declare -A GROUP=( [pihole]="pihole nebula-sync" [node-red]=node-red [node-exporter]=node-exporter )

recreate() { case $1 in # NO_PULL: the image is already there, new or rolled back
  pihole)        NO_PULL=1 "$REPO/services/pihole-secondary/deploy_pi.sh" ;;
  node-red)      r bash -s < "$REPO/scripts/wol-sender/start_nodered_on_pi.sh" ;;
  node-exporter) NO_PULL=1 "$REPO/services/node-exporter/deploy_pi.sh" ;;
esac; }
answers() { case $1 in
  pihole)        [ -n "$(dig +short +time=2 +tries=1 @$IP example.com)" ] &&
                 [ "$(dig +short +time=2 +tries=1 @$IP doubleclick.net)" = 0.0.0.0 ] &&
                 [ "$(r docker inspect -f '{{.State.Running}}' nebula-sync)" = true ] ;;
  node-red)      curl -sf -m 5 -o /dev/null "http://$IP:1880/" ;;
  node-exporter) curl -sf -m 5 "http://$IP:9100/metrics" | grep '^node_load1 ' >/dev/null ;;
esac; }
healthy() { # npm install makes node-red slow to start; ask for two passes in a row
  local good=0
  for _ in $(seq 50); do
    if answers "$1"; then good=$((good + 1)); [ $good -ge 2 ] && return 0; else good=0; fi
    sleep 5
  done; return 1
}
notify() {
  local token; token=$(sed -n 's/^NTFY_UPDATES_TOKEN=//p' "$REPO/.env.ntfy" | tr -d "\"'")
  [ -n "$token" ] && curl -sS -m 10 -o /dev/null -H "Authorization: Bearer $token" -H "Title: $1" \
    -H "Priority: $2" -H "Tags: package" -d "$3" http://127.0.0.1:8127/homelab-updates || true
}

echo "[$(date '+%F %T')] checking"
new=()
for n in "${!IMAGE[@]}"; do
  ids=$(r "docker pull -q ${IMAGE[$n]} >/dev/null && docker image inspect -f '{{.Id}}' ${IMAGE[$n]} && docker inspect -f '{{.Image}}' $n") ||
    { echo "could not check $n"; notify "Pi: update check failed" 3 "Could not pull or inspect $n"; exit 1; }
  [ "$(sed -n 1p <<<"$ids")" = "$(sed -n 2p <<<"$ids")" ] || new+=("$n")
done
echo "new images: ${new[*]:-none}"
[ "${1:-}" = --check ] && exit 0
[ ${#new[@]} -gt 0 ] || exit 0

done_=(); failed=()
for g in pihole node-red node-exporter; do
  members=(); for n in ${GROUP[$g]}; do [[ " ${new[*]} " == *" $n "* ]] && members+=("$n"); done
  [ ${#members[@]} -gt 0 ] || continue
  # Never take the Pi's DNS down while xero's is not answering.
  if [ "$g" = pihole ] && [ -z "$(dig +short +time=3 @192.168.1.123 example.com)" ]; then
    echo "xero's Pi-hole is not answering; leaving the Pi's alone"; failed+=("pihole skipped"); continue
  fi
  for n in ${GROUP[$g]}; do r "docker tag \$(docker inspect -f '{{.Image}}' $n) rollback/$n:prev"; done
  echo "updating ${members[*]}"
  if recreate "$g" && healthy "$g"; then done_+=("${members[@]}"); echo "$g ok"; continue; fi
  echo "$g failed its check; putting the old image back"
  for n in ${GROUP[$g]}; do r "docker tag rollback/$n:prev ${IMAGE[$n]}"; done
  if recreate "$g" && healthy "$g"; then failed+=("$g (old version restored)"); else failed+=("$g (STILL DOWN)"); fi
done
r docker image prune -f >/dev/null
msg="Updated: ${done_[*]:-none}. Failed: ${failed[*]:-none}."
echo "$msg"
if [ ${#failed[@]} -gt 0 ]; then notify "Pi: container update failed" 4 "$msg"; exit 1; fi
notify "Pi: ${#done_[@]} container(s) updated" 2 "$msg"
