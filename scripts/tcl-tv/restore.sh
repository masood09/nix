#!/usr/bin/env bash
# Compares the TV with a saved copy and, with --apply, puts the copy back.
#
#   TV_ADDR=<address> [TV_JUMP=<ssh host>] ./restore.sh settings [--apply] [directory]
#   TV_ADDR=<address> [TV_JUMP=<ssh host>] ./restore.sh picture  [--apply] [directory]
#
# settings: sound, HDMI and input names. Restart the TV afterwards.
# picture:  the input and picture mode on screen. TCL's calls can write that mode or
#           every mode at once, so run it once per mode; README.md lists them.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$here/lib.sh"
what=${1:-}
[ "$what" = settings ] || [ "$what" = picture ] || die "usage: restore.sh settings|picture [--apply] [directory]"
shift
apply=
[ "${1:-}" != --apply ] || { apply=1; shift; }
[ $# -le 1 ] || die "usage: restore.sh settings|picture [--apply] [directory]"
data=${1:-$here/data}

restore_settings() {
    [ -s "$data/settings.tsv" ] || die "no $data/settings.tsv"
    local space key value n=0
    read_settings >"$work/now"
    comm -23 <(sort "$data/settings.tsv") "$work/now" >"$work/diff"
    while IFS=$'\t' read -r space key value; do
        # The key is written unquoted, so it is checked apart from the value.
        [[ $space =~ ^(system|secure|global)$ && $key =~ ^[a-z0-9_]+$ && $key =~ $wanted_settings && $value != *[!A-Za-z0-9\ \;:,._%/+-]* ]] ||
            die "refusing an unexpected line in settings.tsv: $key"
        n=$((n + 1))
        printf '%s %s: %s -> %s\n' "$space" "$key" \
            "$(gawk -F'\t' -v s="$space" -v k="$key" '$1 == s && $2 == k { print $3 }' "$work/now")" "$value"
        printf "settings put %s %s '%s'\n" "$space" "$key" "$value" >>"$work/put"
    done <"$work/diff"
    [ "$n" -gt 0 ] || { echo "settings already match"; return; }
    [ -n "$apply" ] || { echo "$n would change; add --apply to write them"; return; }
    tv <"$work/put"
    read_settings >"$work/now"
    comm -23 <(sort "$data/settings.tsv") "$work/now" | cut -f2 >"$work/left"
    [ ! -s "$work/left" ] || die "the TV did not keep: $(tr '\n' ' ' <"$work/left")"
    echo "$n written; restart the TV so its sound service loads them"
}

# field:name:call. Calls marked w take window, scope, value, action; s take scope,
# value, action. Scope 0 is the current mode (1 is every mode) and action 2 is apply and
# save, as TCL's own settings page sends them when it changes one mode.
fields='0:backlight:s100 1:brightness:w29 2:contrast:w31 3:hue:w33 4:sharpness:w35 5:saturation:w37
6:black_stretch:w39 7:blue_stretch:w41 8:noise_reduction:w43 9:mpeg_noise_reduction:w45
10:dynamic_contrast:w47 11:decontour:w49 12:gamma:s51 13:colour_temperature:w53 16:rgb_mode:w68
17:colour_enhance:w70 19:colour_space:w72 20:motion_clarity:w76 21:motion_smoothing:w78
22:motion_blur:w80 23:motion_judder:w82 24:led_motion:w84 25:dynamic_tone_mapping:w90
29:energy_saving:s102 31:local_dimming:s96 49:peak_brightness:peak'

restore_picture() {
    [ -s "$data/picture.tsv" ] || die "no $data/picture.tsv"
    local device mode row entry field name call want now n=0
    device=$(picture_device)
    mode=$(picture_mode)
    [[ $device =~ ^[0-9]+$ && $mode =~ ^[0-9]+$ ]] || die "cannot tell the input and mode on screen"
    row=$(gawk -F'\t' -v d="$device" -v m="$mode" '$1 == d && $2 == m' "$data/picture.tsv")
    [ -n "$row" ] || die "the copy has no values for input $device, mode $mode"
    echo "input $device, picture mode $mode"
    # shellcheck disable=SC2086
    read_store "$device" "$mode" "$(printf '%s\n' $fields | cut -d: -f1 | tr '\n' ' ')" >"$work/now"
    for entry in $fields; do
        IFS=: read -r field name call <<<"$entry"
        want=$(cut -f$((field + 3)) <<<"$row")
        now=$(gawk -v f="$field" '$3 == f { print $4 }' "$work/now")
        [[ $want =~ ^-?[0-9]+$ && $now =~ ^-?[0-9]+$ ]] || die "unreadable value for $name"
        # Below zero means the mode has no such setting.
        [ "$want" -ge 0 ] || continue
        echo "$field $name $want" >>"$work/check"
        [ "$want" != "$now" ] || continue
        n=$((n + 1))
        echo "$name: $now -> $want"
        case $call in
            w*) echo "service call tcl_tv_display ${call#w} i32 0 i32 0 i32 $want i32 2" ;;
            s*) echo "service call tcl_tv_display ${call#s} i32 0 i32 $want i32 2" ;;
            peak) echo "service call tcl_tv_display 185 i32 19 i32 0 s16 '0,$want,2'" ;;
        esac >>"$work/put"

    done
    [ "$n" -gt 0 ] || { echo "every field this script writes already matches"; return; }
    [ -n "$apply" ] || { echo "$n would change; add --apply to write them"; return; }
    # The calls act on whatever is on screen when they run.
    [ "$(picture_device) $(picture_mode)" = "$device $mode" ] || die "the input or mode changed; nothing written"
    tv <"$work/put" >/dev/null
    read_store "$device" "$mode" "$(cut -d' ' -f1 "$work/check" | tr '\n' ' ')" >"$work/now"
    gawk 'FNR == NR { now[$3] = $4; next } now[$1] != $3 { print $2 " is " now[$1] ", wanted " $3 }' \
        "$work/now" "$work/check" >"$work/left"
    [ ! -s "$work/left" ] || { cat "$work/left"; die "the TV did not keep every value"; }
    echo "$n written and read back"
}

connect
"restore_$what"
