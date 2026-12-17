#!/bin/sh
# Link the unit into systemd --user and start it. Safe to re-run.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
ln -sfn "$here/claude-rc.service" "$HOME/.config/systemd/user/claude-rc.service"
systemctl --user daemon-reload
systemctl --user enable --now claude-rc.service
systemctl --user --no-pager status claude-rc.service | head -12
