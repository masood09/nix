# Shared by save.sh and restore.sh: reading this TV's picture store. Reaching the TV is
# in ../adb-tv.sh. The numbers are calls of the TV's `tcl_tv_display` service and fields
# of its per-mode store, read from TCL's own code on one TV; README.md says how. They
# are not documented and may differ on another model or firmware.
# shellcheck shell=bash disable=SC2034,SC2154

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
