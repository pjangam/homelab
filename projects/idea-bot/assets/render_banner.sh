#!/bin/sh
# Renders banner.svg to banner.png (1360x480) over a left-to-right blurple gradient.
# ImageMagick ignores SVG gradients, so the background is built here instead.
set -e
cd "$(dirname "$0")"
convert -background none banner.svg /tmp/idea-bot-banner-fg.$$.png
convert -size 480x1360 gradient:'#3a3f9e-#1b1d3a' -rotate 90 +repage \
  /tmp/idea-bot-banner-fg.$$.png -composite banner.png
rm -f /tmp/idea-bot-banner-fg.$$.png
