#!/usr/bin/env bash
# Copies the Shield's settings into data/settings.tsv. Reads only.
#
#   TV_ADDR=<address> [TV_JUMP=<ssh host>] ./save.sh
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR source=../adb-tv.sh
. "$here/../adb-tv.sh"
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$here/lib.sh"
[ $# -eq 0 ] || die "usage: save.sh"
connect
read_settings >"$work/settings"
[ -s "$work/settings" ] || die "no settings read; nothing saved"
cp "$work/settings" "$here/data/settings.tsv"
echo "saved $(wc -l <"$work/settings") settings"
