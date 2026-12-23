#!/usr/bin/env bash
# Installs/updates the media-vlc systemd --user unit. Run ON XERO:
#   services/media-vlc/install.sh xero
#   services/media-vlc/install.sh pi      # copies to the wol Pi over ssh
# Re-run after editing the unit or run.sh. The first run on a host creates its
# ~/.config/media-vlc.env with a random telnet password and prints it: HA's
# VLC integration for that host needs the same password.
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
PI=pramod@192.168.1.124
newpw() { head -c 18 /dev/urandom | base64 | tr -d '/+='; }
case "${1:?usage: $0 xero|pi}" in
  xero)
    env=~/.config/media-vlc.env
    if [ ! -f "$env" ]; then
      (umask 077; printf 'VLC_TELNET_PASSWORD=%s\nVLC_TELNET_HOST=127.0.0.1\nVLC_OUTPUT=--aout=pulse\n' "$(newpw)" > "$env")
      echo "created $env"
    fi
    mkdir -p ~/.config/systemd/user
    sed "s#RUN_SH#$here/run.sh#" "$here/media-vlc.service" > ~/.config/systemd/user/media-vlc.service
    systemctl --user daemon-reload
    systemctl --user enable media-vlc.service
    systemctl --user restart media-vlc.service
    sleep 2
    systemctl --user is-active media-vlc.service
    ;;
  pi)
    root=/home/pramod/homelab/services/media-vlc
    ssh "$PI" "mkdir -p $root ~/.config/systemd/user"
    scp -q "$here/run.sh" "$PI:$root/"
    sed "s#RUN_SH#$root/run.sh#" "$here/media-vlc.service" | ssh "$PI" "cat > .config/systemd/user/media-vlc.service"
    ssh "$PI" "test -f .config/media-vlc.env || (umask 077; printf 'VLC_TELNET_PASSWORD=%s\nVLC_TELNET_HOST=192.168.1.124\nVLC_OUTPUT=--aout=alsa --alsa-audio-device=default:CARD=Headphones\n' '$(newpw)' > .config/media-vlc.env; echo created ~/.config/media-vlc.env)"
    ssh "$PI" 'systemctl --user daemon-reload && systemctl --user enable media-vlc.service &&
      systemctl --user restart media-vlc.service && sleep 3 && systemctl --user is-active media-vlc.service'
    ;;
  *) echo "usage: $0 xero|pi" >&2; exit 2 ;;
esac
