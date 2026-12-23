#!/usr/bin/env bash
# Installs/updates the media-vlc systemd --user unit on xero. Re-run after
# editing media-vlc.service. Creates ~/.config/media-vlc.env with a random
# telnet password the first time; HA's VLC integration needs the same password.
#   services/media-vlc/install.sh
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
env=~/.config/media-vlc.env
if [ ! -f "$env" ]; then
  umask 077
  echo "VLC_TELNET_PASSWORD=$(head -c 18 /dev/urandom | base64 | tr -d '/+=')" > "$env"
  echo "created $env"
fi
mkdir -p ~/.config/systemd/user
cp "$here/media-vlc.service" ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now media-vlc.service
systemctl --user restart media-vlc.service
sleep 2
systemctl --user is-active media-vlc.service
