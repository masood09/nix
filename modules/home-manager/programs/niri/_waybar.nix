# Waybar — status bar for niri.
# Modules: workspaces, window title (left), tray (center), PipeWire audio, network, battery, clock, swaync notifications (right).
# Stylix provides base16 color variables and fonts; addCss = false (set via
# sharedModules in modules/nixos/_stylix.nix) disables its layout CSS.
# Custom styles use lib.mkAfter to append after Stylix.
#
# Shell guard: entire module is disabled when homelab.desktop.shell != "none"
# because the desktop shell provides its own status bar.
{
  config,
  homelabCfg,
  lib,
  pkgs,
  ...
}: let
  niriEnabled = (homelabCfg.desktop.niri.enable or false) && pkgs.stdenv.hostPlatform.isLinux;
  # true when a desktop shell replaces shell-owned desktop UI; this module only
  # cares because Waybar itself is one of the shell-owned components
  shellEnabled = (homelabCfg.desktop.shell or "none") != "none";
  monoFont = config.stylix.fonts.monospace.name;
in {
  config = lib.mkIf (niriEnabled && !shellEnabled) {
    programs = {
      waybar = {
        enable = true;
        systemd = {
          enable = true;
        };

        # Custom CSS appended after Stylix's base16 color definitions
        style = lib.mkAfter ''
          * {
            border: none;
            border-radius: 0px;
            font-family: "${monoFont} Propo", "${monoFont}", sans-serif;
            font-size: 12pt;
            font-weight: bold;
            min-height: 0;
            padding: 0;
            margin: 0;
          }

          window#waybar {
            background: transparent;
          }

          tooltip {
            background: transparent;
          }

          tooltip label {
            background: @base00;
            border: 1px solid @base03;
            border-radius: 12px;
            color: @base05;
            padding: 12px;
          }

          #workspaces {
            background-color: @base00;
            padding: 5px 3px;
            margin: 0 0 0 12px;
            border-radius: 18px;
            border: 1px solid @base01;
            color: @base05;
          }

          #workspaces button {
            padding: 0 6px;
            margin: 0 3px;
            border-radius: 50px;
            color: transparent;
            background-color: @base01;
            transition: all 0.3s ease-in-out;
          }

          #workspaces button.active {
            background-color: @base08;
            color: @base00;
            min-width: 50px;
            transition: all 0.3s ease-in-out;
          }

          #workspaces button.active:hover {
            background-color: @base08;
          }

          #workspaces button:hover {
            background-color: @base09;
            color: @base00;
            border-radius: 16px;
            min-width: 50px;
            background-size: 400% 400%;
          }

          #workspaces button.urgent {
            background-color: @base08;
            color: @base00;
            border-radius: 16px;
            min-width: 50px;
            background-size: 400% 400%;
            transition: all 0.3s ease-in-out;
          }

          #window {
            background-color: @base00;
            padding: 0 15px;
            margin: 0 0 0 12px;
            border-radius: 50px;
            border: 1px solid @base01;
            color: @base0A;
          }

          .modules-right {
            background-color: @base00;
            margin: 0 12px 0 0;
            border-radius: 50px;
            border: 1px solid @base01;
            color: @base0A;
          }

          #battery,
          #clock,
          #pulseaudio,
          #network,
          #custom-notification {
            padding: 0 10px;
          }
        '';

        settings = {
          mainBar = {
            position = "top";
            layer = "top"; # ensure bar renders above niri's window layer
            margin-top = 12;

            modules-left = [
              "niri/workspaces"
              "niri/window"
            ];

            modules-center = [
              "tray"
            ];

            modules-right = [
              "pulseaudio"
              "network"
              "battery"
              "clock"
              "custom/notification"
            ];

            clock = {
              interval = 60;
              format = "{:%b %d %H:%M}";
              max-length = 25;
            };

            "niri/workspaces" = {
              format = "{icon}";
              format-icons = {
                active = "";
                default = "";
              };
            };

            "niri/window" = {
              format = "{}";
              seperate-outputs = true;
            };

            tray = {
              icon-size = 21;
              spacing = 10;
            };

            pulseaudio = {
              format = "{volume}% {icon}";
              format-bluetooth = "{volume}% {icon}";
              format-muted = "";
              format-icons = {
                headphone = "";
                hands-free = "󰋎";
                headset = "󰋎";
                phone = "";
                phone-muted = "";
                portable = "";
                car = "";
                default = ["" ""];
              };
              scroll-step = 1;
              on-click = "pwvucontrol";
              ignored-sinks = ["Easy Effects Sink"];
            };

            network = {
              format = "{ifname}";
              format-wifi = "";
              format-ethernet = "󰊗";
              format-disconnected = ""; # An empty format will hide the module.
              tooltip-format = "{ifname} via {gwaddr} 󰊗";
              tooltip-format-wifi = "{essid} ({signalStrength}%) ";
              tooltip-format-ethernet = "{ifname} ";
              tooltip-format-disconnected = "Disconnected";
              max-length = 50;
            };

            battery = {
              interval = 60;
              states = {
                warning = 30;
                critical = 15;
              };
              format = "{capacity}% {icon}";
              format-charging = "{capacity}% 󰂅";
              format-icons = ["󰂎" "󰁻" "󰁾" "󰂀" "󰁹"];
              max-length = 25;
            };

            "custom/notification" = {
              tooltip = true;
              format = "{icon}";
              format-icons = {
                notification = "󱅫";
                none = "󰂜";
                dnd-notification = "󰂠";
                dnd-none = "󰪓";
                inhibited-notification = "󰂛";
                inhibited-none = "󰪑";
                dnd-inhibited-notification = "󰂛";
                dnd-inhibited-none = "󰪑";
              };
              return-type = "json";
              exec-if = "which swaync-client";
              exec = "swaync-client -swb";
              on-click = "swaync-client -t -sw";
              on-click-right = "swaync-client -d -sw";
              escape = true;
            };
          };
        };
      };
    };
  };
}
