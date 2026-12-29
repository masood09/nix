# Shared by save.sh and restore.sh.
# shellcheck shell=bash disable=SC2034

# The Android settings worth putting back: animations, HDMI control, game mode (ALLM),
# upscaling, fan, click sounds, Android backup, Wi-Fi scanning,
# the remote's menu button, sleep and screensaver, and Projectivy's accessibility
# service, which is how it handles the Home button.
wanted_settings='^(window_animation_scale|transition_animation_scale|animator_duration_scale|hdmi_(control_[a-z_]+|one_touch_play_enabled|volume_control)|allm_mode|nv_(upscale_detail|upscale_filter|volume_control_mode|power_mode|default_power_mode|fan_mode)|customize_menu_(option|hold_option|double_press_option)|sound_effects_enabled|screen_off_timeout|sleep_timeout|screensaver_(enabled|components|activate_on_sleep|activate_on_dock)|wake_gesture_enabled|accessibility_enabled|enabled_accessibility_services|backup_enabled|wifi_scan_always_enabled|wifi_wakeup_enabled|stay_on_while_plugged_in)$'
