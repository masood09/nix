# Shared by save.sh and restore.sh: reaching the TV, and reading its picture store.
# The numbers are calls of the TV's `tcl_tv_display` service and fields of its
# per-mode store, read from TCL's own code on one TV; README.md says how. They are
# not documented and may differ on another model or firmware.
# shellcheck shell=bash

# One sort order everywhere, so saved copies compare line by line.
export LC_ALL=C

die() { printf 'tcl-tv: %s\n' "$*" >&2; exit 1; }

# TV_ADDR is the TV's address, with an optional :port. TV_JUMP names an SSH host to
# go through, for a machine whose network cannot reach the TV.
connect() {
    command -v adb >/dev/null || die "adb not found; run inside: nix shell nixpkgs#android-tools"
    command -v gawk >/dev/null || die "gawk not found; run inside: nix shell nixpkgs#gawk"
    [ -n "${TV_ADDR:-}" ] || die "set TV_ADDR to the TV's address"
    local target=$TV_ADDR
    [[ $target == *:* ]] || target=$target:5555
    work=$(mktemp -d)
    trap disconnect EXIT
    if [ -n "${TV_JUMP:-}" ]; then
        ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -M -S "$work/ssh" -f -N \
            -L "127.0.0.1:15555:$target" "$TV_JUMP" || die "no tunnel through $TV_JUMP"
        target=127.0.0.1:15555
    fi
    serial=$target
    adb connect "$serial" >/dev/null
    # The TV asks for permission on screen the first time, and after a reset.
    for _ in $(seq 1 60); do
        [ "$(adb -s "$serial" get-state 2>/dev/null)" = device ] && return
        sleep 1
    done
    die "no connection; allow USB debugging on the TV's screen and try again"
}

disconnect() {
    [ -z "${serial:-}" ] || adb disconnect "$serial" >/dev/null 2>&1 || true
    [ ! -S "$work/ssh" ] || ssh -S "$work/ssh" -O exit "$TV_JUMP" 2>/dev/null || true
    rm -rf "$work"
}

# Runs the shell script on stdin on the TV.
tv() { adb -s "$serial" shell sh; }

# Turns "<tag> Result: Parcel(...)" lines into "<tag> <value>". A reply is a status
# word, then a number, or a length and UTF-16 text.
decode() {
    gawk -v kind="$1" '
        { i = index($0, "Result:"); tag = substr($0, 1, i - 1); r = substr($0, i)
          gsub(/\047[^\047]*\047\)?/, "", r); gsub(/0x[0-9a-f]+:/, "", r)
          sub(/Result: Parcel\(/, "", r); n = split(r, a, /[ \t\r\n)]+/); k = 0
          for (j = 1; j <= n; j++) if (a[j] ~ /^[0-9a-f]{8}$/) w[++k] = a[j]
          if (w[1] != "00000000" || k < 2) { print tag "ERR"; next }
          v = strtonum("0x" w[2])
          if (kind == "int") { print tag (v >= 2147483648 ? v - 4294967296 : v); next }
          if (v > 200) { print tag "ERR"; next }
          o = ""; c = 0
          for (j = 3; j <= k && c < v; j++) {
              o = o sprintf("%c", strtonum("0x" substr(w[j], 5, 4))); c++
              if (c < v) { o = o sprintf("%c", strtonum("0x" substr(w[j], 1, 4))); c++ }
          }
          print tag o }'
}

picture_mode() { echo 'service call tcl_tv_display 27' | tv | decode int; }
picture_device() { echo "service call tcl_tv_display 186 i32 14 i32 0 s16 ''" | tv | tr '\n' ' ' | decode str; }

# Reads the store without switching modes: devices, modes, then fields, as lists.
read_store() {
    printf 'for d in %s; do for m in %s; do for f in %s; do\n' "$1" "$2" "$3" >"$work/read"
    cat >>"$work/read" <<'TV'
echo "$d $m $f $(service call tcl_tv_display 186 i32 18 i32 0 s16 "$d,$m,$f" | tr '\n' ' ')"
done; done; done
TV
    tv <"$work/read" | decode str
}

# The Android settings worth putting back. Volume is left out, because Android's audio
# service manages it and it is quick to set by hand.
wanted_settings='^(tcl_sys_audio_(sound_|eq_band_|balance|night_mode|atmos|channel_|spdif|decoder_type_|dolby_dts_type|vertical_sound_field|aiaq_|gamemaster_sound_mode|ad_volume|adescription_volume|hearing_aid$|inputlevel|system_option_type_|self_dev_soundeffects|[a-z0-9_]+_(surround_virtualizer|bass_enhancer|dialog_enhancer|definition)$)|tcl_sys_(aq_game_master_switch|sound_effects_type|speaker_wifi_audio_sound_mode|cec_symphony_mode|network_standby_enabled|lights_led_indicator_)|tcl_sys_hdmi_|tcl_app_setting_audio_delay$|tcl_app_settings_picture_apply_mode$|tcl_hdmi_source_switching_opt$|tcl_keypress_sound_support$|tcl_device_out_type$|earc_enabled$|hdmi_(control|system_audio|earc)_|tcl_app_cec_|tv_send_standby_on_sleep$|tv_wake_on_one_touch_play$|intelligent_sound_adaptive_volume$|sound_effects_(enabled|type)$|screensaver_enabled$|sleep_timeout$|tv_input_custom_labels$|tv_input_hidden_inputs$)'

read_settings() {
    local space
    for space in system secure global; do
        echo "settings list $space" | tv | tr -d '\r' | gawk -v s="$space" -v want="$wanted_settings" '
            { i = index($0, "="); k = substr($0, 1, i - 1); v = substr($0, i + 1)
              if (i && k ~ want && v != "null") print s "\t" k "\t" v }'
    done | sort
}
