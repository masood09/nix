#!/usr/bin/env bash
# Draws Projectivy's card for Melange: cards/melange.png, in the style of the other cards.
#
#   ./melange-card.sh <skin.estuary folder>      (for the font)
#
# Needs ImageMagick: nix shell nixpkgs#imagemagick
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
"$here/../kodi/mark.sh" "$work/mark.png"
magick -size 960x540 gradient:'#4a3831'-'#2e2320' \
    \( "$work/mark.png" -resize 190x190 \) -gravity north -geometry +0+110 -composite \
    \( -background none -font "$1/fonts/NotoSans-Regular.ttf" -fill '#ebdbb2' -pointsize 64 label:Melange \) -gravity north -geometry +0+345 -composite \
    "$here/cards/melange.png"
