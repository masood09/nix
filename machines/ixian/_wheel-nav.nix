# Wheel nav — moves around Steam's menus with the Moza wheel's buttons.
#
# Steam sees the wheelbase only as a plain joystick and never uses it for its
# own UI. A small listener (_wheel-nav.py, whose header has the rules) turns
# the wheel's D-pad, A and B into the arrow keys, Enter and Escape of a
# virtual keyboard, and only while Steam's own UI is in front, never inside a
# game. It runs as the console user, which reaches Gamescope's X display
# without an Xauthority (as _game-state.nix does), and needs the input group
# for the wheel and the uinput group for /dev/uinput.
#
# Untested until deployed: that Gamescope forwards a uinput keyboard to
# Steam's UI, and which keys (if any) Steam answers for the wheel's Home and
# Menu buttons; both are on the sim mode checklist in docs/inventory.org.
{
  config,
  lib,
  pkgs,
  ...
}: let
  gamingUser = config.homelab.desktop.gaming.user;
  wheelNav =
    pkgs.writers.writePython3 "wheel-nav" {
      flakeIgnore = ["E501"];
    }
    (builtins.readFile ./_wheel-nav.py);
in {
  config = {
    hardware = {
      # The uinput module, /dev/uinput as root:uinput 0660 and the group.
      uinput = {
        enable = true;
      };
    };

    systemd = {
      services = {
        wheel-nav = {
          description = "Move around Steam's menus with the wheel's buttons";
          wantedBy = ["multi-user.target"];

          serviceConfig = {
            ExecStart = "${wheelNav} ${lib.getExe pkgs.xprop}";
            Restart = "always";
            RestartSec = 5;

            User = gamingUser;
            SupplementaryGroups = ["input" "uinput"];

            DevicePolicy = "closed";
            DeviceAllow = ["char-input r" "/dev/uinput rw"];
            PrivateTmp = false; # Gamescope's X socket is in /tmp/.X11-unix
            ProtectHome = true;
            ProtectSystem = "strict";
            NoNewPrivileges = true;
            RestrictAddressFamilies = ["AF_UNIX"];
          };
        };
      };
    };
  };
}
