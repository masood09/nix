#!/usr/bin/env bash
# Copies the TV's picture, sound and HDMI settings into a directory (default: data/
# beside this script). Reads only; the TV stays in its picture mode. Takes several
# minutes, because the TV answers one value at a time.
#
#   TV_ADDR=<address> [TV_JUMP=<ssh host>] ./save.sh [directory]
#
# DEVICES and MODES narrow what is read, for a quick check into another directory.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR source=../adb-tv.sh
. "$here/../adb-tv.sh"
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$here/lib.sh"
[ $# -le 1 ] || die "usage: save.sh [directory]"
[ -n "${1:-}" ] || [ -z "${DEVICES:-}${MODES:-}" ] ||
    die "name a directory when narrowing, so the full copy is not overwritten"
out=${1:-$here/data}
# 1-3 tuners and AV, 15-18 HDMI 1-4, 21 apps and the home screen.
devices=${DEVICES:-1 2 3 15 16 17 18 21}
modes=${MODES:-$(seq -s ' ' 0 60)}

connect
mkdir -p "$out"
read_store "$devices" "$modes" "$(seq -s ' ' 0 50)" >"$work/store"
want=$(($(wc -w <<<"$devices") * $(wc -w <<<"$modes") * 51))
good=$(gawk 'NF == 4 && $4 ~ /^-?[0-9]+$/' "$work/store" | wc -l)
[ "$good" -eq "$want" ] || die "read $good of $want picture values; nothing saved"
read_settings >"$work/settings"
[ -s "$work/settings" ] || die "no settings read; nothing saved"
# One line per input and mode: the two, then fields 0 to 50.
gawk '{ k = $1 "\t" $2; if (k != p) { if (p != "") print l; l = k; p = k } l = l "\t" $4 }
      END { print l }' "$work/store" >"$out/picture.tsv"
cp "$work/settings" "$out/settings.tsv"
printf 'saved %s picture values and %s settings to %s\n' "$good" "$(wc -l <"$out/settings.tsv")" "$out"
