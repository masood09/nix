# Shared by tcl-tv/ and nvidia-shield/: reaching an Android TV device over ADB, its
# Android settings, and switching its apps. Callers set `wanted_settings`.
# shellcheck shell=bash disable=SC2154

# One sort order everywhere, so saved copies compare line by line.
export LC_ALL=C

die() { printf '%s: %s\n' "$(basename "$0")" "$*" >&2; exit 1; }

# TV_ADDR is the device's address, with an optional :port. TV_JUMP names an SSH host to
# go through, for a machine whose network cannot reach the device.
connect() {
    command -v adb >/dev/null || die "adb not found; run inside: nix shell nixpkgs#android-tools"
    command -v gawk >/dev/null || die "gawk not found; run inside: nix shell nixpkgs#gawk"
    [ -n "${TV_ADDR:-}" ] || die "set TV_ADDR to the device's address"
    local target=$TV_ADDR port
    [[ $target == *:* ]] || target=$target:5555
    work=$(mktemp -d)
    trap disconnect EXIT
    if [ -n "${TV_JUMP:-}" ]; then
        port=$((20000 + RANDOM % 20000))
        ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -M -S "$work/ssh" -f -N \
            -L "127.0.0.1:$port:$target" "$TV_JUMP" || die "no tunnel through $TV_JUMP"
        target=127.0.0.1:$port
    fi
    serial=$target
    adb connect "$serial" >/dev/null
    # It asks for permission on screen the first time, and after a reset.
    for _ in $(seq 1 60); do
        [ "$(adb -s "$serial" get-state 2>/dev/null)" = device ] && return
        sleep 1
    done
    die "no connection; allow USB debugging on the device's screen and try again"
}

disconnect() {
    [ -z "${serial:-}" ] || adb disconnect "$serial" >/dev/null 2>&1 || true
    [ ! -S "$work/ssh" ] || ssh -S "$work/ssh" -O exit "$TV_JUMP" 2>/dev/null || true
    rm -rf "$work"
}

# Runs the shell script on stdin on the device.
tv() { adb -s "$serial" shell sh; }

read_settings() {
    local space
    for space in system secure global; do
        echo "settings list $space" | tv | tr -d '\r' | gawk -v s="$space" -v want="$wanted_settings" '
            { i = index($0, "="); k = substr($0, 1, i - 1); v = substr($0, i + 1)
              if (i && k ~ want && v != "null") print s "\t" k "\t" v }'
    done | sort
}

# Compares the device with a saved settings file; with a second argument, writes the
# differences and reads them back. Sets `changed` to the number of differences.
sync_settings() {
    [ -s "$1" ] || die "no $1"
    local space key value
    changed=0
    read_settings >"$work/now"
    comm -23 <(sort "$1") "$work/now" >"$work/diff"
    while IFS=$'\t' read -r space key value; do
        # The key is written unquoted, so it is checked apart from the value.
        [[ $space =~ ^(system|secure|global)$ && $key =~ ^[a-z0-9_]+$ && $key =~ $wanted_settings && $value != *[!A-Za-z0-9\ \;:,._%/+-]* ]] ||
            die "refusing an unexpected line in $(basename "$1"): $key"
        changed=$((changed + 1))
        printf '%s %s: %s -> %s\n' "$space" "$key" \
            "$(gawk -F'\t' -v s="$space" -v k="$key" '$1 == s && $2 == k { print $3 }' "$work/now")" "$value"
        printf "settings put %s %s '%s'\n" "$space" "$key" "$value" >>"$work/put"
    done <"$work/diff"
    [ "$changed" -gt 0 ] || { echo "settings already match"; return; }
    [ -n "${2:-}" ] || { echo "$changed settings would change"; return; }
    # The last line keeps one refused write from ending the script before the read-back.
    { cat "$work/put"; echo true; } | tv
    read_settings >"$work/now"
    comm -23 <(sort "$1") "$work/now" | cut -f2 >"$work/left"
    [ ! -s "$work/left" ] || die "not kept: $(tr '\n' ' ' <"$work/left")"
    echo "$changed settings written"
}

# Without these the device could lose its picture, sound, remote or home screen, or the
# connections these scripts and Home Assistant use.
needed='^(com\.tcl\.(tv|tvinput|systemserver|systemui\.plugin|providers\.config|autopair|android\.webview)|com\.android\.(tv\.settings|systemui|shell|bluetooth|inputdevices|keychain|certinstaller|se|location\.fused|vending|(providers|networkstack|wifi|permission)(\..*)?)|com\.google\.android\.(gms|gsf|webview|packageinstaller|permissioncontroller|tv\.remote\.service|tungsten\.setupwraith|apps\.tv\.launcherx|tvlauncher|backdrop|inputmethod\.latin|ext\..*)|com\.mediatek\.(network|speakerservice)|com\.nvidia\.(nvaudiosvc|NvCPLSvc|shieldservice|blakepairing|irtuner|ControllerMapper|packagemanagerservice|wifi\.countrycode|avsync|bluetooth\.ShieldBluetoothManager|shield\.(remote\.server|nvcustomize)|shieldtech\..*)|com\.dolby\..*|com\.tvos|com\.spocky\.projengmenu|org\.xbmc\.kodi)$'

# Reads a list into `apps`: one package a line, # for comments.
read_apps() {
    [ -s "$1" ] || die "no $1"
    local app
    mapfile -t apps < <(sed 's/#.*//; s/[[:space:]]//g; /^$/d' "$1")
    for app in "${apps[@]}"; do
        [[ $app =~ ^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$ ]] || die "not a package name: $app"
        # Calendar storage is the one provider nothing here uses.
        [[ ! $app =~ $needed || $app = com.android.providers.calendar ]] || die "the device needs $app; take it off the list"
    done
}

# Prints "<package> on|off|missing" for each of `apps`.
app_state() {
    echo 'pm list packages; echo =; pm list packages -d' | tv | tr -d '\r' >"$work/apps"
    if ! grep -qx = "$work/apps" || ! grep -q "^package:" "$work/apps"; then
        die "the device did not list its apps"
    fi
    gawk 'FNR == NR { if ($0 == "=") off = 1; else s[substr($0, 9)] = off ? "off" : "on"; next }
          { print $0, ($0 in s) ? s[$0] : "missing" }' "$work/apps" <(printf '%s\n' "${apps[@]}")
}

# Moves every one of `apps` to a state: off, on, or missing (deleted).
switch_apps() {
    local goal=$1 verb left
    case $goal in
        off) verb='disable-user --user 0' ;;
        on) verb='enable --user 0' ;;
        missing) verb=uninstall ;;
    esac
    app_state | gawk -v v="$verb" -v g="$goal" '$2 != g && $2 != "missing" { print "pm " v " " $1 }' >"$work/do"
    [ -s "$work/do" ] || { echo "nothing to change"; return; }
    { cat "$work/do"; echo true; } | tv >/dev/null
    left=$(app_state | gawk -v g="$goal" '$2 != g && $2 != "missing" { print $1 }')
    [ -z "$left" ] || die "still not $goal: ${left//$'\n'/ }"
    echo "$(wc -l <"$work/do") now $goal"
}
