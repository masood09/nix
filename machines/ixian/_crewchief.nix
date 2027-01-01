# Crew Chief for ACC — spotter and race engineer, run in Wine on a hidden screen.
#
# Crew Chief is a Windows program, and the linux-simracing-utils installer
# (github.com/srounce/linux-simracing-utils) gives it a Wine of its own plus
# Winecarte, which bridges ACC's shared memory out of Steam's Proton prefix
# into it. Three things keep it safe to run next to a game:
#
#   * Pinned: the installer commit (fetched by Nix, with a content hash), the
#     Wine and Winecarte release tags, and the Crew Chief MSI (its download has
#     no version, so a copy is kept and its checksum checked). Nothing
#     updates by itself.
#   * Hidden: it draws on a virtual X display (Xvnc, VNC on localhost only),
#     never on Gamescope's. To use it, tunnel over SSH and open a VNC viewer.
#   * Tied to sim mode: its units hang off the Steam session
#     (gamescope-session.target) and only start when the mode is sim, so console
#     mode and inference mode are untouched, and they stop when the session does.
#
# Crew Chief's own settings (game, voices, the mute button, its 2 GB sound
# pack) are state in its Wine environment under the gaming user's home, set once
# over VNC. They are not in Nix, and survive rebuilds.
#
# Install once, by hand, with ACC closed: sudo crewchiefctl install. It is never
# started by a deploy or at boot. crewchiefctl also starts, stops and reads the
# units of the console user's session, which has no SSH of its own.
#
# Three upstream gaps the install unit covers (see docs/agents/tech-debt.md):
#   * winetricks must be on the PATH (the installer exits without it).
#   * The installer patches the ELF interpreter of Wine's bin/ only; the loader
#     in lib/wine/x86_64-unix/ still points at /lib64, which NixOS does not
#     have, so the first prefix start fails with "Could not start dynamically
#     linked executable". It is patched once, with the interpreter bin/wine got.
#   * The installer turns Wine's evdev and SDL input backends off and leaves
#     hidraw on, which the console user may not open for the Moza base (it has
#     no uaccess rule, and opening it system-wide could change how ACC sees the
#     wheel). Crew Chief then lists no controller. The prefix is switched to
#     evdev (DisableInput 0, DisableHidraw 1) after every installer run, because
#     each run sets its own values again.
#
# ACC's side (broadcasting.json for the spotter) is not here. ACC binds its
# UDP listener on every interface, so the firewall is what keeps port 9000
# local; an assertion below fails the build if it is ever opened.
{
  config,
  lib,
  pkgs,
  ...
}: let
  gamingUser = config.homelab.desktop.gaming.user;
  home = "/home/${gamingUser}";
  dir = "${home}/sim-tools";
  cache = "${home}/.cache/sim-tools";

  # Hand-maintained pins. To update one, read the upstream change, change the
  # value here, and run crewchiefctl install again with ACC closed.
  pins = {
    installer = {
      rev = "16564e4d1b1f33162194c62fc13f40c698c9a750";
      hash = "sha256-SOXYsmOk7ANmk/R+RzJQqD2iw0DVcjoxq2ogHjh99eo=";
    };
    # Wine is sangria, srounce/wine; Winecarte is srounce/winecarte. Both are
    # fetched by the installer from GitHub releases by tag, without a checksum.
    wine = "sangria-11.19-pre3";
    winecarte = "v0.6.2";
    msi = {
      version = "4.19.6.2";
      sha256 = "ea21fb13b2c97459f0cc32a65c4be6fc3c5d49493f1533ce4c81ed4801e36420";
    };
  };

  installerSource = pkgs.fetchFromGitHub {
    owner = "srounce";
    repo = "linux-simracing-utils";
    inherit (pins.installer) rev hash;
  };

  # Crew Chief's screen. Display 77 is far from Gamescope's (:0, :1); VNC is
  # 5900 plus the display number, on localhost only. The installer gets a
  # separate display so it never collides with a running session.
  display = 77;
  installDisplay = 78;
  vncPort = 5900 + display;

  # ACC's Steam app id, for "is the game running?" checks, and the port its
  # broadcasting API listens on.
  accAppId = "805550";
  accUdpPort = 9000;

  sessionTarget = "gamescope-session.target";

  # Start only in sim mode, and only once installed, so nothing fails or runs
  # before the install and console mode never sees any of it.
  simOnly = pkgs.writeShellScript "crewchief-sim-only" ''
    [ "$(cat /run/console-mode/mode 2>/dev/null)" = sim ]
  '';
  installed = "${dir}/bin/lsu-launch-wrapper";

  waitForDisplay = pkgs.writeShellScript "crewchief-wait-display" ''
    for _ in $(seq 1 100); do
      [ -S /tmp/.X11-unix/X${toString display} ] && exit 0
      sleep 0.2
    done
    echo "the display :${toString display} did not come up" >&2
    exit 1
  '';

  # Crew Chief's own path uses backslashes, which a unit's ExecStart would
  # read as escapes; a script keeps them literal.
  runCrewChief = pkgs.writeShellScript "crewchief-run" ''
    exec ${installed} 'C:\CrewChiefV4\CrewChiefV4.exe'
  '';

  crewchiefInstall = pkgs.writeShellApplication {
    name = "crewchief-install";
    runtimeInputs = [
      config.nix.package
      pkgs.bash
      pkgs.cabextract
      pkgs.coreutils
      pkgs.curl
      pkgs.diffutils
      pkgs.findutils
      pkgs.gawk
      pkgs.gnugrep
      pkgs.gnused
      pkgs.gnutar
      pkgs.gzip
      pkgs.p7zip
      pkgs.patchelf
      pkgs.procps
      pkgs.tigervnc
      pkgs.unzip
      pkgs.winetricks
      pkgs.xz
    ];
    text = ''
      dir=${dir}
      cache=${cache}
      log() { printf 'crewchief-install: %s\n' "$*"; }

      if pgrep -f 'reaper SteamLaunch AppId=${accAppId}' >/dev/null; then
        log "ACC is running; close it first. The install is heavy on CPU and disk."
        exit 1
      fi

      # The MSI: a kept copy whose checksum is pinned. The download has no
      # version, so a different file from the site is refused, not installed.
      msi="$cache/CrewChiefV4-${pins.msi.version}.msi"
      want=${pins.msi.sha256}
      install -d -m 0700 "$cache"
      if [ ! -e "$msi" ]; then
        log "downloading the Crew Chief ${pins.msi.version} MSI"
        curl -fsSL --retry 3 -H 'Referer: https://thecrewchief.org' \
          -o "$msi.part" https://thecrewchief.org/downloads/CrewChiefV4.msi
        have="$(sha256sum "$msi.part" | cut -d' ' -f1)"
        if [ "$have" != "$want" ]; then
          rm -f "$msi.part"
          log "thecrewchief.org now serves a different MSI (sha256 $have), not the pinned ${pins.msi.version}. Not installing it."
          log "Look at what changed, then update pins.msi in machines/ixian/_crewchief.nix."
          exit 1
        fi
        chmod 444 "$msi.part"
        mv "$msi.part" "$msi"
      fi
      have="$(sha256sum "$msi" | cut -d' ' -f1)"
      if [ "$have" != "$want" ]; then
        log "the kept MSI has checksum $have, not the pinned $want; remove it to download again"
        exit 1
      fi

      # The installer's own files come from the pinned commit; everything the
      # installer creates (bin, var, pfx, log) stays where it is.
      install -d -m 0755 "$dir"
      for f in install.sh LICENSE README.md lib modules; do
        rm -rf "''${dir:?}/$f"
        cp -r --no-preserve=mode,ownership "${installerSource}/$f" "$dir/$f"
      done
      chmod -R u+w "$dir/lib" "$dir/modules"
      chmod +x "$dir/install.sh"
      cp "$msi" "$dir/CrewChiefV4.msi"

      # wine's loader, see the header.
      patch_loader() {
        local good target
        good="$(patchelf --print-interpreter "$dir/var/wine/bin/wine" 2>/dev/null)" || return 1
        target="$dir/var/wine/lib/wine/x86_64-unix/wine"
        [ -f "$target" ] || return 1
        if [ "$(patchelf --print-interpreter "$target")" != "$good" ]; then
          patchelf --set-interpreter "$good" "$target"
          log "patched the Wine loader to $good"
        fi
      }

      # A screen of its own for the installer's wineboot and .NET setups.
      Xvnc :${toString installDisplay} -localhost -nolisten tcp -SecurityTypes None -geometry 1280x800 -depth 24 >/dev/null 2>&1 &
      xvnc=$!
      trap 'kill "$xvnc" 2>/dev/null || true' EXIT
      for _ in $(seq 1 50); do
        [ -S /tmp/.X11-unix/X${toString installDisplay} ] && break
        sleep 0.2
      done
      export DISPLAY=:${toString installDisplay}
      uid="$(id -u)"
      export XDG_RUNTIME_DIR="/run/user/$uid"

      export LSU_SKIP_UPDATE=1
      export LSU_REPO=srounce/linux-simracing-utils
      export LSU_BRANCH=${pins.installer.rev}
      export UNATTENDED=1
      export LSU_WINE_CHANNEL=prerelease
      export LSU_WINE_VERSION=${pins.wine}
      export LSU_WINECARTE_VERSION=${pins.winecarte}

      run_installer() { (cd "$dir" && bash install.sh --modules crewchief); }

      patch_loader || true
      if ! run_installer; then
        log "the installer stopped; patching the Wine loader if it needs it, and trying once more"
        patch_loader || { log "no Wine to patch, giving up"; exit 1; }
        run_installer
      fi
      patch_loader

      # Each installer run sets its own input values; these are ours.
      export WINEPREFIX="$dir/pfx"
      export WINEDEBUG=-all
      export PATH="$dir/bin:$PATH"
      bus='HKLM\System\CurrentControlSet\Services\winebus'
      wine reg add "$bus" /v DisableInput /t REG_DWORD /d 0 /f
      wine reg add "$bus" /v DisableHidraw /t REG_DWORD /d 1 /f
      wineserver -w
      wineserver -k || true

      printf 'installer %s\nwine %s\nwinecarte %s\ncrewchief %s (msi sha256 %s)\n' \
        ${pins.installer.rev} ${pins.wine} ${pins.winecarte} ${pins.msi.version} ${pins.msi.sha256} >"$dir/.pins"
      log "done; it runs with the next sim mode session"
    '';
  };

  crewchiefctl = pkgs.writeShellApplication {
    name = "crewchiefctl";
    runtimeInputs = [pkgs.coreutils pkgs.systemd];
    text = ''
      user=${gamingUser}
      user_units="crewchief-display crewchief-wm crewchief"
      ctl() { systemctl --user --machine="$user@.host" "$@"; }

      [ "$(id -u)" = 0 ] || { echo "crewchiefctl: run it with sudo" >&2; exit 1; }

      case "''${1:-}" in
        install)
          systemctl start --no-block crewchief-install.service
          echo "started; follow it with: journalctl -fu crewchief-install"
          ;;
        status)
          # shellcheck disable=SC2086
          ctl status --no-pager $user_units || true
          ;;
        start|stop|restart)
          ctl "$1" crewchief
          ;;
        logs)
          journalctl --no-pager -n "''${2:-80}" _UID="$(id -u "$user")" \
            _SYSTEMD_USER_UNIT=crewchief.service + _SYSTEMD_USER_UNIT=crewchief-display.service + _SYSTEMD_USER_UNIT=crewchief-wm.service
          ;;
        vnc)
          echo "on your laptop: ssh -N -L ${toString vncPort}:127.0.0.1:${toString vncPort} <ixian>"
          echo "then:           vncviewer 127.0.0.1::${toString vncPort}"
          ;;
        *)
          echo "usage: sudo crewchiefctl install|status|start|stop|restart|logs [lines]|vnc" >&2
          exit 2
          ;;
      esac
    '';
  };

  # What every Crew Chief user unit shares: the console user only, only
  # once installed, and only in sim mode, following the Steam session.
  sessionUnit = {
    partOf = [sessionTarget];
    wantedBy = [sessionTarget];
    unitConfig = {
      ConditionUser = gamingUser;
      ConditionPathExists = installed;
    };
  };
in {
  config = {
    assertions = [
      {
        assertion = let
          fw = config.networking.firewall;
          perInterface = lib.concatMap (i: i.allowedUDPPorts) (lib.attrValues fw.interfaces);
          inRange = lib.any (r: r.from <= accUdpPort && accUdpPort <= r.to) fw.allowedUDPPortRanges;
        in
          !(lib.elem accUdpPort (fw.allowedUDPPorts ++ perInterface)) && !inRange;
        message = "ixian: UDP ${toString accUdpPort} (ACC's broadcasting API) must stay closed in the firewall; Crew Chief reaches it on localhost. See machines/ixian/_crewchief.nix.";
      }
    ];

    environment = {
      systemPackages = [crewchiefctl];
    };

    systemd = {
      services = {
        crewchief-install = {
          description = "Install Crew Chief for ACC (pinned; run by hand)";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          # Started by crewchiefctl install only, never by a deploy or at boot.
          restartIfChanged = false;
          serviceConfig = {
            Type = "oneshot";
            User = gamingUser;
            Group = "users";
            ExecStart = lib.getExe crewchiefInstall;
            TimeoutStartSec = "2h";
            Nice = 10;
            CPUWeight = 50;
          };
        };
      };

      user = {
        services = {
          crewchief-display =
            sessionUnit
            // {
              description = "Crew Chief's hidden screen (VNC on localhost only)";
              serviceConfig = {
                ExecCondition = simOnly;
                ExecStart = "${pkgs.tigervnc}/bin/Xvnc :${toString display} -localhost -nolisten tcp -SecurityTypes None -AlwaysShared -geometry 1280x800 -depth 24";
                Restart = "on-failure";
                RestartSec = 10;
              };
            };

          crewchief-wm =
            sessionUnit
            // {
              description = "Window manager for Crew Chief's hidden screen";
              requires = ["crewchief-display.service"];
              after = ["crewchief-display.service"];
              environment = {
                DISPLAY = ":${toString display}";
              };
              serviceConfig = {
                ExecCondition = simOnly;
                ExecStartPre = waitForDisplay;
                ExecStart = "${pkgs.openbox}/bin/openbox";
                Restart = "on-failure";
                RestartSec = 10;
              };
            };

          crewchief =
            sessionUnit
            // {
              description = "Crew Chief (spotter and race engineer) for ACC";
              requires = ["crewchief-display.service" "crewchief-wm.service"];
              after = ["crewchief-display.service" "crewchief-wm.service"];
              path = [
                pkgs.bash
                pkgs.coreutils
                pkgs.findutils
                pkgs.gawk
                pkgs.gnugrep
                pkgs.gnused
                pkgs.procps
              ];
              environment = {
                DISPLAY = ":${toString display}";
                WINEPREFIX = "${dir}/pfx";
                WINEDEBUG = "-all";
              };
              serviceConfig = {
                ExecCondition = simOnly;
                ExecStartPre = waitForDisplay;
                ExecStart = runCrewChief;
                ExecStop = "${dir}/bin/wineserver -k";
                KillMode = "control-group";
                TimeoutStopSec = 20;
                # Below the game in CPU and disk priority: ACC's frame rate is
                # the thing that must not change.
                Nice = 10;
                CPUWeight = 20;
                IOSchedulingClass = "best-effort";
                IOSchedulingPriority = 7;
                # A crash restarts it; closing it yourself does not.
                Restart = "on-failure";
                RestartSec = 15;
              };
            };
        };
      };
    };
  };
}
