#!/bin/sh
# Started by media-vlc.service. -I cli with --lua-config, not -I telnet with
# --telnet-host/--telnet-password: VLC 3.0.20's telnet wrapper binds 0.0.0.0
# whatever --telnet-host says, and given a --lua-config it drops the
# password; cli takes both from the config. Kept out of the unit because
# systemd eats the nested quotes the Lua config needs.
exec /usr/bin/cvlc -I cli \
  --lua-config "cli={host='telnet://127.0.0.1:4212',password='${VLC_TELNET_PASSWORD:?}'}" \
  --aout=pulse --no-video
