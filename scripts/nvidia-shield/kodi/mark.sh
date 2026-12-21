#!/usr/bin/env bash
# Draws Melange's mark: a round badge with a sun over two dunes.
#
#   ./mark.sh <out.png>      360 x 360, on a transparent ground
#
# Needs ImageMagick: nix shell nixpkgs#imagemagick
set -euo pipefail
out=$1
magick -size 720x720 gradient:'#2b150d'-'#c9702a' \
    \( -size 720x720 radial-gradient:'#fbd57acc'-'#fbd57a00' -roll -0+-170 \) -compose Over -composite \
    -fill '#fbe3a0' -draw "circle 360,250 360,196" \
    -fill '#b5521b' -draw "path 'M0,470 C150,372 310,410 450,466 C550,505 640,474 720,436 L720,720 L0,720 Z'" \
    -fill none -stroke '#fe8019' -strokewidth 5 -draw "path 'M0,470 C150,372 310,410 450,466 C550,505 640,474 720,436'" \
    -fill '#46210f' -stroke none -draw "path 'M0,566 C130,510 290,540 420,594 C540,640 640,604 720,566 L720,720 L0,720 Z'" \
    \( -size 720x720 xc:none -fill white -draw "circle 360,360 360,6" \) -alpha set -compose DstIn -composite \
    \( -size 720x720 xc:none -fill none -stroke '#fabd2f' -strokewidth 10 -draw "circle 360,360 360,12" \) -compose Over -composite \
    -resize 360x360 "$out"
