#!/usr/bin/env bash
# Shows which of the listed apps are on, and switches them off or back on. They sit in
# the TV's read-only system area, so off is as far as it goes without root.
#
#   TV_ADDR=<address> [TV_JUMP=<ssh host>] ./apps.sh [--apply | --undo] [list]
#
# list: one package a line, # for comments (default: data/apps-off.txt).
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR source=../adb-tv.sh
. "$here/../adb-tv.sh"
goal=
case ${1:-} in
    --apply) goal=off; shift ;;
    --undo) goal=on; shift ;;
esac
[ $# -le 1 ] && [[ ${1:-} != -* ]] || die "usage: apps.sh [--apply | --undo] [list]"
read_apps "${1:-$here/data/apps-off.txt}"
connect
app_state
[ -z "$goal" ] || switch_apps "$goal"
