#!/usr/bin/env bash
# Compares the Shield with data/ and, with --apply, puts it back: the home screen, the
# apps deleted and switched off, the settings, and Wi-Fi off when it is on a cable.
#
#   TV_ADDR=<address> [TV_JUMP=<ssh host>] ./restore.sh [--apply]
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR source=../adb-tv.sh
. "$here/../adb-tv.sh"
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$here/lib.sh"
apply=
[ "${1:-}" != --apply ] || { apply=1; shift; }
[ $# -eq 0 ] || die "usage: restore.sh [--apply]"
# Both lists are checked before anything is touched.
read_apps "$here/data/apps-deleted.txt"
read_apps "$here/data/apps-off.txt"

home=com.spocky.projengmenu/.ui.home.MainActivity
google=com.google.android.tvlauncher
current_home() {
    echo 'cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME' |
        tv | tr -d '\r' | tail -1
}

connect
apps=("${home%%/*}")
projectivy=$(app_state)
[ "$projectivy" = "${apps[0]} on" ] || die "install Projectivy Launcher first; nothing changed"

echo "== home screen"
now=$(current_home)
if [ "$now" = "$home" ]; then
    echo "already Projectivy"
elif [ -z "$apply" ]; then
    echo "$now -> $home"
else
    # Android prefers Google's home screen for as long as it is on, so Projectivy can
    # only be checked once it is off. It goes straight back on if that fails.
    echo "cmd package set-home-activity $home" | tv >/dev/null
    apps=("$google")
    switch_apps off >/dev/null
    if [ "$(current_home)" != "$home" ]; then
        switch_apps on >/dev/null
        die "Projectivy did not take over, so Google's home screen is back on; nothing else changed"
    fi
    echo "now Projectivy; Google's is off"
fi

echo "== apps to delete"
read_apps "$here/data/apps-deleted.txt"
app_state | gawk '$2 != "missing" { n++; print $1 } END { print n + 0 " still installed" }'
[ -z "$apply" ] || switch_apps missing

echo "== apps to switch off"
read_apps "$here/data/apps-off.txt"
app_state | gawk '$2 == "on" { n++; print $1 } END { print n + 0 " still on" }'
[ -z "$apply" ] || switch_apps off

echo "== settings"
sync_settings "$here/data/settings.tsv" $apply

echo "== Wi-Fi"
wifi=$(echo 'settings get global wifi_on; ip route get 1.1.1.1 2>/dev/null' | tv | tr -d '\r')
if [ "${wifi%%$'\n'*}" = 0 ]; then
    echo "already off"
elif [[ $wifi != *"dev eth0"* ]]; then
    echo "left on, because the Shield is not using a network cable"
elif [ -z "$apply" ]; then
    echo "on, and would be switched off"
else
    echo 'svc wifi disable' | tv
    echo "switched off"
fi
[ -n "$apply" ] || echo "compared only; add --apply to change the Shield"
