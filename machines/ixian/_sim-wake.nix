# Sim wake — starts sim mode from the Moza R5 wheelbase.
#
# Tap three wheel buttons in order (codes 301, 300, 643) and a listener (_sim-wake.py,
# whose header has the rules) creates /run/console-mode/sim. console-mode sees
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
      # ttyACM interface. There is no desktop and Gaming Mode cannot add a
      # non-Steam game, so gamectl registers a Boxflat tile (--tool in
      # _gamectl.nix); it appears once Steam has restarted.
      systemPackages = [
        pkgs.boxflat
      ];
    };

    nixpkgs = {
      # Boxflat runs inside Steam's FHS sandbox, where /etc is a tmpfs holding
      # only Steam's own two udev rules, and it looks for
      # /etc/udev/rules.d/99-boxflat.rules there: it answered "No udev rules
      # detected" on 2026-12-29 although the host has the file. Binding the
      # host's rules directory over the sandbox's puts it (and the host's
      # other rules, Steam's own included) in view.
      #
      # An overlay inside Jovian's package scope, not on pkgs.steam and not on
      # programs.steam.package: Jovian does not touch pkgs.steam, it defines its
      # own Steam in jovianPackages, and both its gamescope-session (the Steam
      # Gaming Mode starts) and programs.steam.package take it from there.
      # Overriding the module's package changed only the system's steam
      # command, and an override of pkgs.steam changed nothing the session
      # uses (both read from the running bwrap arguments and the session
      # derivation). overrideScope rebuilds the scope with this Steam, so
      # gamescope-session and steam-run pick it up. Jovian's overlay comes
      # first (its module is imported first); its fhsenv appends its own bwrap
      # arguments to these.
      overlays = [
        (_final: prev: {
          jovianPackages = prev.jovianPackages.overrideScope (_self: super: {
            steam = super.steam.override (old: {
              extraBwrapArgs =
                (old.extraBwrapArgs or [])
                ++ [
                  "--ro-bind /etc/udev/rules.d /etc/udev/rules.d"
                ];
            });
          });
        })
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

            # Not a DynamicUser: its runtime directory is a symlink into
            # /run/private, which only root can enter, so console-mode never
            # saw the file (found on the host on 2026-12-29). It runs as
            # console-mode's own user and writes into that unit's directory,
            # where console-mode and controller-wake already read.
            User = "console-mode";
            Group = "console-mode";
            # /dev/input/event* nodes are root:input 0660.
            SupplementaryGroups = ["input"];
            # The same directory console-mode declares, with the same
            # settings: a restart of either unit (a deploy) keeps the request
            # file, since removing it would end a race.
            RuntimeDirectory = "console-mode";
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
