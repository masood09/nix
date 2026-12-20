#!/usr/bin/env bash
# Shows which of the listed apps are on, and switches them off or back on. They sit in
# the TV's read-only system area, so off is as far as it goes without root.
#
#   TV_ADDR=<address> [TV_JUMP=<ssh host>] ./apps.sh [--apply | --undo] [list]
#
# list: one package a line, # for comments (default: data/apps-off.txt).
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$here/lib.sh"
verb=
case ${1:-} in
    --apply) verb=disable-user goal=off; shift ;;
    --undo) verb=enable goal=on; shift ;;
esac
[ $# -le 1 ] && [[ ${1:-} != -* ]] || die "usage: apps.sh [--apply | --undo] [list]"
list=${1:-$here/data/apps-off.txt}
[ -s "$list" ] || die "no $list"

# Off, these could cost the picture, sound, remote, home screen, or the connections
# this script and Home Assistant use.
needed='^(com\.tcl\.(tv|tvinput|systemserver|systemui\.plugin|providers\.config|autopair|android\.webview)|com\.android\.(tv\.settings|systemui|shell|bluetooth|inputdevices|keychain|certinstaller|se|location\.fused|(providers|networkstack|wifi|permission)(\..*)?)|com\.google\.android\.(gms|gsf|webview|packageinstaller|permissioncontroller|tv\.remote\.service|apps\.tv\.launcherx|inputmethod\.latin|ext\..*)|com\.mediatek\.(network|speakerservice)|com\.dolby\..*|com\.tvos)$'

mapfile -t apps < <(sed 's/#.*//; s/[[:space:]]//g; /^$/d' "$list")
for app in "${apps[@]}"; do
    [[ $app =~ ^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$ ]] || die "not a package name: $app"
    [[ ! $app =~ $needed ]] || die "the TV needs $app; take it off the list"
done

state() {
    echo 'pm list packages; echo =; pm list packages -d' | tv | tr -d '\r' >"$work/apps"
    grep -qx = "$work/apps" || die "the TV did not list its apps"
    gawk 'FNR == NR { if ($0 == "=") off = 1; else s[substr($0, 9)] = off ? "off" : "on"; next }
          { print $0, ($0 in s) ? s[$0] : "missing" }' "$work/apps" <(printf '%s\n' "${apps[@]}")
}

connect
state | tee "$work/now"
[ -n "$verb" ] || exit 0
gawk -v v="$verb" -v g="$goal" '$2 != g && $2 != "missing" { print "pm " v " --user 0 " $1 }' "$work/now" >"$work/do"
[ -s "$work/do" ] || { echo "nothing to change"; exit 0; }
tv <"$work/do" >/dev/null
left=$(state | gawk -v g="$goal" '$2 != g && $2 != "missing" { print $1 }')
[ -z "$left" ] || die "still not $goal: ${left//$'\n'/ }"
echo "$(wc -l <"$work/do") switched $goal"
