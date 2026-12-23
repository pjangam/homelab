#!/bin/sh
# Started by media-vlc.service. Host settings come from ~/.config/media-vlc.env:
#   VLC_TELNET_PASSWORD  HA's VLC integration logs in with it
#   VLC_TELNET_HOST      xero 127.0.0.1 (HA is on the same host); Pi its LAN address
#   VLC_OUTPUT           xero --aout=pulse (Bluetooth); Pi the headphone jack
# -I cli with --lua-config, not -I telnet with --telnet-host/--telnet-password:
# VLC 3.0.20's telnet wrapper binds 0.0.0.0 whatever --telnet-host says, and
# given a --lua-config it drops the password; cli takes both from the config.
# Kept out of the unit because systemd eats the nested quotes the Lua config needs.
# At boot the Pi's LAN address can arrive after this starts (After=network-online
# is a no-op in user units), and VLC would then run with no telnet port: wait for it.
h=${VLC_TELNET_HOST:-127.0.0.1}
i=0
while ! ip -o addr show | grep -q " $h/" && [ $i -lt 120 ]; do sleep 1; i=$((i + 1)); done
# shellcheck disable=SC2086  # VLC_OUTPUT is several arguments
exec /usr/bin/cvlc -I cli \
  --lua-config "cli={host='telnet://$h:4212',password='${VLC_TELNET_PASSWORD:?}'}" \
  ${VLC_OUTPUT:---aout=pulse} --no-video
