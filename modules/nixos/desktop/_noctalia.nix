# Noctalia desktop shell — bar, notifications, lock screen, wallpaper.
# nixpkgs 26.11 ships programs.noctalia, which installs the package and the
# freedesktop sound theme the shell needs at runtime, so the package is no
# longer pulled from a flake input. The HM module is part of home-manager
# 26.11 and configured in modules/home-manager/programs/niri/_noctalia.nix,
# while Niri owns startup via programs.niri.settings.spawn-at-startup in
# modules/home-manager/programs/niri/default.nix.
# The upstream module's systemd user service and recommendedServices stay off
# here: Niri already starts the shell, so a second unit would double-start it,
# and NetworkManager, Bluetooth, UPower and power-profiles-daemon come from the
# machines' own hardware and network blocks.
# When active, the HM niri module skips shell-replaceable programs
# (waybar, swaync, swaylock, swaybg, udiskie) via the shellEnabled guard.
# swayidle remains unconditional for session-side before-sleep locking.
{
  config,
  lib,
  ...
}: let
  homelabCfg = config.homelab;
in {
  config = lib.mkIf (homelabCfg.desktop.enable && homelabCfg.desktop.shell == "noctalia") {
    programs.noctalia.enable = true;
  };
}
