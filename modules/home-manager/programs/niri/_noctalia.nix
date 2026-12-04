# Noctalia desktop shell (home-manager side, v5) — activates the Home Manager
# module and declares its settings. `programs.noctalia` is a Home Manager module
# in its own right from 26.11, so it is not wired through mkNixOSDesktopConfig;
# this file configures it when desktop.shell == "noctalia".
#
# v5 is a ground-up rewrite of v4: the namespace is `programs.noctalia` (was
# `noctalia-shell`), config is `~/.config/noctalia/config.toml` (was
# settings.json), and the schema is entirely different (TOML, snake_case widget
# IDs, per-widget `[widget.<name>]` tables).
#
# Source of truth: this file is the ONLY source of truth for settings. Noctalia
# also keeps a writable `~/.local/state/noctalia/settings.toml` that the Settings
# UI writes to and which deep-merges *over* this config at runtime — so any tweak
# made in the GUI shadows what is declared here. To stay reproducible, make
# changes here (capture the desired values with `noctalia config export merged`),
# not in the UI, and clear the state overrides after deploying:
#   rm ~/.local/state/noctalia/settings.toml && noctalia msg config-reload
# Keys below were validated against the installed version's schema
# (`noctalia config export full`); config is also validated at build time
# (validateConfig). Unknown keys only warn; only a wrong value type fails.
#
# Theming: Stylix 26.11 gained a Noctalia target (stylix.targets.noctalia, on
# whenever Stylix and the shell are both enabled), so the palette, theme
# mode/source, shell font, popups/desktop opacities and the default wallpaper
# are written by Stylix, not here. Restating any of them collides with the
# target, which is an evaluation error, so what is left below is the parts the
# target does not touch.
{
  config,
  homelabCfg,
  lib,
  options,
  pkgs,
  ...
}: let
  # Guard against machines where the shell has no place: the option namespace
  # exists wherever Home Manager runs, macOS included, but the shell is Linux
  # only (Home Manager asserts that).
  hasNoctaliaOption = options.programs ? noctalia;
  shellIsNoctalia = hasNoctaliaOption && ((homelabCfg.desktop.shell or "none") == "noctalia") && pkgs.stdenv.hostPlatform.isLinux;
  # Only render the Bluetooth bar widget on machines that actually expose
  # Bluetooth in the machine-level hardware profile; desktops without an
  # adapter should not show a dead control.
  bluetoothEnabled = homelabCfg.hardware.bluetooth.enable or false;

  stylixEnabled = config.stylix.enable or false;
in {
  config = lib.mkIf shellIsNoctalia (lib.optionalAttrs hasNoctaliaOption {
    programs = {
      noctalia = {
        enable = true;

        settings = {
          # Stylix writes theme.source, theme.custom_palette, theme.mode and the
          # custom palette itself. Only a machine that turns Stylix off needs a
          # theme named here.
          theme = lib.optionalAttrs (!stylixEnabled) {
            mode = "dark";
            source = "builtin";
            builtin = "Gruvbox";
          };

          shell = {
            clipboard_enabled = true;
            polkit_agent = true;
            password_style = "random";
            animation = {
              enabled = true;
            };
            panel = {
              control_center_placement = "floating";
              control_center_position = "center";
            };
          };

          # Control Center dashboard (the panel, not the bar button).
          control_center = {
            hidden_tabs = ["calendar"];
            sidebar = "full";
            sidebar_section = "full";
          };

          bar = {
            main = {
              position = "top";
              # Stylix's target themes the dock, notifications and the OSD, not
              # the bar, so the bar's own opacity stays here.
              background_opacity = 0.6;
              radius = 12;
              thickness = 40;
              margin_ends = 10;
              margin_edge = 10;
              concave_edge_corners = false;
              padding = 18;
              widget_spacing = 15;
              scale = 1.0;
              reserve_space = true;
              shadow = true;

              start = ["workspaces" "active_window" "media"];
              center = [];
              # Bluetooth only on machines with an adapter; clipboard next to tray.
              end =
                ["tray" "clipboard"]
                ++ lib.optional bluetoothEnabled "bluetooth"
                ++ ["battery" "volume" "brightness" "clock" "notifications" "control-center"];
            };
          };

          # Per-widget tweaks. Numeric fields are floats (schema types them as
          # doubles; a bare int would fail validation).
          widget = {
            workspaces = {
              display = "none";
            };
            active_window = {
              max_length = 500.0;
              title_scroll = "on_hover";
            };
            media = {
              max_length = 500.0;
              title_scroll = "on_hover";
              hide_when_no_media = true;
            };
            tray = {
              drawer = false;
            };
            battery = {
              display_mode = "glyph";
            };
            volume = {
              show_label = true;
            };
            brightness = {
              show_label = true;
            };
            clock = {
              format = "{:%a, %b %d %Y %H:%M}";
              tooltip_format = "{:%H:%M %a, %b %d}";
            };
            notifications = {
              hide_when_no_unread = false;
            };
            # Restore the NixOS logo on the Control Center bar button (v4 used the
            # distro logo). Points at noctalia's own bundled distro asset;
            # colorized (tinted to the theme accent) to match the current setup.
            "control-center" = {
              custom_image = "${config.programs.noctalia.package}/share/noctalia/assets/images/distros/nixos.svg";
              custom_image_colorize = true;
            };
          };

          # On-screen display (volume/brightness) centred at the bottom. Its
          # opacity comes from stylix.opacity.popups via the Stylix target.
          osd = {
            position = "bottom_center";
            offset_y = 40;
          };

          # Resolve location from IP (feeds weather / night light / auto theme).
          location = {
            auto_locate = true;
          };

          # Disable system-resource sampling (no sysmon widgets in use).
          system = {
            monitor = {
              enabled = false;
            };
          };

          # No dock.
          dock = {
            enabled = false;
          };

          # Idle policy: screen off at 10 min, lock 1 min later, suspend at 30 min,
          # with a surface-colour fade before an idle action fires.
          idle = {
            pre_action_fade_seconds = 5.0;
            behavior = {
              "screen-off" = {
                timeout = 600;
                action = "screen_off";
                enabled = true;
              };
              lock = {
                timeout = 660;
                action = "lock";
                enabled = true;
              };
              "lock-and-suspend" = {
                timeout = 1800;
                action = "suspend";
                enabled = true;
              };
            };
          };

          # NB: the wallpaper is not written here either. Stylix's target sets
          # `wallpaper.default.path` to the Stylix image, which is what enforces
          # it declaratively.
        };
      };
    };
  });
}
