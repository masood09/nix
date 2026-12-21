#!/usr/bin/env bash
# Puts Projectivy's look back: wallpaper, app cards and settings, from projectivy/.
#
#   TV_ADDR=<address> [TV_JUMP=<ssh host>] ./look.sh --apply
#
# Replaces Projectivy's settings and rows. The Shield asks first: choose OK there.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR source=../adb-tv.sh
. "$here/../adb-tv.sh"
[ "$*" = --apply ] || die "usage: look.sh --apply (replaces Projectivy's settings)"
command -v go >/dev/null || die "go not found; run inside: nix shell nixpkgs#go"
app=com.spocky.projengmenu
# Projectivy can read files ADB puts here, but not in Downloads.
files=/storage/emulated/0/Android/data/$app/files

connect
go run "$here/projectivy/plbackup/main.go" encrypt <"$here/projectivy/settings.json" >"$work/look.plbackup"
apps=("$app")
projectivy=$(app_state)
[ "$projectivy" = "$app on" ] || die "install Projectivy Launcher first; nothing changed"
echo "mkdir -p $files/cards $files/wallpapers $files/backups" | tv
for f in cards/melange.png cards/smarttube.png cards/play-store.png wallpapers/cosy-retreat-sunset.jpg; do
    adb -s "$serial" push "$here/projectivy/$f" "$files/$f" >/dev/null
done
adb -s "$serial" push "$work/look.plbackup" "$files/backups/look.plbackup" >/dev/null
# am can report a failed launch in its output alone.
opened=$(echo "am start -a android.intent.action.VIEW -d file://$files/backups/look.plbackup -t application/octet-stream -n $app/.ui.launcherActivities.ImportSettingsActivity 2>&1" | tv)
case $opened in *Error* | *Exception*) die "files copied, but the import screen did not open: $opened" ;; esac
echo "copied; choose OK on the Shield to replace Projectivy's settings"
