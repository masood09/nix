# Sim wake — starts sim mode from the Moza R5 wheelbase.
#
# Tap three wheel buttons in order (codes 301, 300, 643) and a listener (_sim-wake.py,
# whose header has the rules) creates /run/sim-wake/active. console-mode sees
# the file and runs the Steam session on the monitor with the TV output off
# (see _display-output.nix); it never touches Home Assistant or the TV. When
# the wheelbase is switched off and stays gone for 30 seconds the listener
# removes the file and the mode ends, after which ixian suspends as it does
# after console mode. A shorter USB dropout changes nothing.
#
# Switching the base on should wake ixian from suspend through the wakeup flag
# on the ASMedia hub it sits behind (_suspend.nix). That is untested: it is an
# item on the sim mode checklist in docs/inventory.org.
{
  config,
  pkgs,
  ...
}: let
  simWake =
    pkgs.writers.writePython3 "sim-wake" {
      flakeIgnore = ["E501"];
    }
    (builtins.readFile ./_sim-wake.py);
in {
  config = {
    environment = {
      # Boxflat configures the base (force, rotation, wheel rim) over its
      # ttyACM interface. There is no desktop: add it to Steam as a non-Steam
      # game (boxflat in the console account's PATH) from Gaming Mode's
      # desktop-less menu, or run it from another machine's session.
      systemPackages = [
        pkgs.boxflat
      ];
    };

    services = {
      udev = {
        # Its rules give the logged-in user (uaccess) the Moza ttyACM device
        # and /dev/uinput, so the console account needs no extra group.
        packages = [
          pkgs.boxflat
        ];
      };
    };

    systemd = {
      services = {
        sim-wake = {
          description = "Start sim mode from the wheelbase (tap 301, 300, 643) and end it when the base goes";
          wantedBy = ["multi-user.target"];

          serviceConfig = {
            ExecStart = simWake;
            Restart = "always";
            RestartSec = 5;

            DynamicUser = true;
            # /dev/input/event* nodes are root:input 0660.
            SupplementaryGroups = ["input"];
            # console-mode reads the file it creates, so the directory is
            # world-readable, and a restart of this unit (a deploy) keeps it:
            # removing it would end a race.
            RuntimeDirectory = "sim-wake";
            RuntimeDirectoryMode = "0755";
            RuntimeDirectoryPreserve = "yes";

            DevicePolicy = "closed";
            DeviceAllow = ["char-input r"];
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
