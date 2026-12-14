#!/usr/bin/env bash
# Installs or updates the backup and scrub timers: sudo projects/hdd-backup/install.sh
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
cd "$(dirname "$(readlink -f "$0")")"
command -v pv >/dev/null && command -v sdparm >/dev/null || apt-get install -y --no-install-recommends pv sdparm
LOG=$(readlink -f ../..)/hdd-backup.log
touch "$LOG"; chown "${SUDO_USER:-root}:" "$LOG"
install -m 644 hdd-backup{,-scrub}.{service,timer} hdd-backup-alert@.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now hdd-backup.timer hdd-backup-scrub.timer
systemctl start --no-block hdd-backup.service
echo "Installed. A backup run has started: tail -f $LOG"
