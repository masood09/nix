# Display outputs — which of ixian's two displays a mode uses.
#
#   mode          Gamescope drives                   audio
#   console       HDMI (TV, through the sync box)    the TV
#   sim           DisplayPort (monitor)              the monitor
#   idle          nothing
#
# Nothing is ever disabled: no connector is forced off, in the kernel or on its
# command line. Forcing one off (status "off", and the "d" video= flag) was
# tried first, and DisplayPort then lost its monitor after suspends (the EDID
# read failed at the resume and never recovered, 2026-12-29) and the TV's EDID
# did not show up for console mode the next morning. Whether forcing was the
# cause is not established; it is what was removed. With both displays on,
# Gamescope has to be told which to use: Jovian starts it with
# -O '*',eDP-1, which ranks every external screen the same, and its own
# priority list (read in 3.17.2's DRMBackend.cpp) takes "<name>,*" to mean that
# name first and anything else after, so a wrapper (below) rewrites that one
# argument per mode and leaves every other gamescope command line alone.
#
# `display-output <mode>` runs as root and only asks the kernel to detect the
# wanted connector, then waits for its EDID (and for the monitor's 1440p).
# Units start it through the template below, and polkit lets the
# controller-wake listener start the console-early one (console-mode's own
# module grants it the rest). The session is never running while it switches
# (it refuses). Measured on 2026-12-29: after a connector is forced off, the
# first `detect` reports connected with only fallback modes, and a second one
# brings the real list back, so the wait re-asks every 2 s.
#
# Refresh rates. Gamescope starts on the connector's first mode, the monitor's
# preferred 60 Hz one, and Steam has no refresh setting here (measured
# 2026-12-29), so the pre-start hook writes the monitor's line into Gamescope's
# own mode file (modes.cfg, "<make> <model>:<W>x<H>@<Hz>", which it reads for an
# external screen before falling back to the first mode; read in 3.17.2's
# DRMBackend.cpp). The TV has no such line and keeps its preferred 3840x2160
# at 60 Hz (its mode in Gamescope's log). There is no video= parameter for the
# monitor: @144 made the kernel build its own timing, which amdgpu rejects
# ("User-defined mode not supported"), and the EDID already lists the real
# 144 Hz mode. VRR stays off until the monitor has been tried at 144 Hz
# (Steam's own switch).
#
# From a shell, to ask the kernel to look at a display again:
#   sudo display-output rescue --force   (DisplayPort)
#   sudo display-output console --force  (HDMI)
{
  lib,
  pkgs,
  ...
}: let
  dp = "DP-2";
  hdmi = "HDMI-A-1";
  dpMode = "2560x1440";
  stateDir = "/run/display-output";

  displayOutput = pkgs.writeShellApplication {
    name = "display-output";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.systemd
    ];
    text = ''
      mode="''${1:-status}"
      force=""
      case "''${2:-}" in
        --force) force=yes ;;
        "") ;;
        *) echo "usage: display-output idle|console|console-early|sim|rescue|status [--force]" >&2; exit 2 ;;
      esac
      state_file=${lib.escapeShellArg "${stateDir}/state"}

      log() { echo "display-output: $*" >&2; }

      # Connectors are found by name: the card number can change.
      connector() {
        local dir
        for dir in /sys/class/drm/card*-"$1"; do
          if [ -d "$dir" ]; then
            echo "$dir"
            return 0
          fi
        done
        log "no connector $1"
        return 1
      }

      record() {
        mkdir -p ${lib.escapeShellArg stateDir}
        chmod 0755 ${lib.escapeShellArg stateDir}
        printf '%s %s\n' "$1" "$(date +%s)" >"$state_file.tmp"
        chmod 0644 "$state_file.tmp"
        mv "$state_file.tmp" "$state_file"
      }

      current() {
        if [ -r "$state_file" ]; then
          cut -d' ' -f1 "$state_file"
        else
          echo none
        fi
      }

      # $1 connector, $2 seconds to wait, $3 dp or hdmi (what "ready" means).
      on() {
        local dir end
        dir="$(connector "$1")"
        end=$(($(date +%s) + $2))
        while :; do
          echo detect >"$dir/status"
          sleep 2
          if [ "$(cat "$dir/status")" = connected ]; then
            case "$3" in
              dp) if [ "$(wc -c <"$dir/edid")" -gt 0 ] && grep -q "^${dpMode}" "$dir/modes"; then return 0; fi ;;
              *) if [ "$(wc -c <"$dir/edid")" -gt 0 ]; then return 0; fi ;;
            esac
          fi
          if [ "$(date +%s)" -ge "$end" ]; then
            return 1
          fi
        done
      }

      case "$mode" in
        status)
          for name in ${dp} ${hdmi}; do
            dir="$(connector "$name")"
            echo "$name: $(cat "$dir/status") edid=$(wc -c <"$dir/edid") enabled=$(cat "$dir/enabled")"
          done
          echo "last mode: $(current)"
          exit 0
          ;;
        idle | console | console-early | sim | rescue) ;;
        *)
          echo "usage: display-output idle|console|console-early|sim|rescue|status [--force]" >&2
          exit 2
          ;;
      esac

      # Not while Gamescope runs: a detect would reach it as a hotplug. The
      # same mode again is a no-op, so a restarted controller can re-assert it.
      if [ -z "$force" ] && systemctl is-active --quiet display-manager.service; then
        if [ "$(current)" = "$mode" ]; then
          log "the session is running and already on $mode"
          exit 0
        fi
        log "refusing to switch to $mode while the session runs"
        exit 3
      fi

      case "$mode" in
        idle)
          record idle
          ;;
        console)
          if on ${hdmi} 90 hdmi; then
            record console
          else
            log "the TV gave no EDID within 90 s"
            record idle
            exit 1
          fi
          ;;
        console-early)
          # The controller gesture, before Home Assistant is asked to wake the
          # TV: HDMI has to be probing for the sync box to find a live input
          # 3, but the TV is not on yet, so nothing is waited for here.
          # console-mode's own console switch (once the sensor is on) waits.
          echo detect >"$(connector ${hdmi})/status"
          record console
          ;;
        sim)
          if on ${dp} 30 dp; then
            record sim
          else
            log "the monitor gave no EDID with ${dpMode} within 30 s"
            record idle
            exit 1
          fi
          ;;
        rescue)
          if ! on ${dp} 20 dp; then
            log "the monitor gave no EDID with ${dpMode}"
          fi
          record rescue
          ;;
      esac
      log "outputs: $mode"
    '';
  };

  # Puts the monitor's mode line in Gamescope's mode file before the session
  # starts (see the header). The other lines stay, and the monitor's own line is
  # replaced each time, so a mode picked in Steam for it does not outlast a
  # session. The file's name is Gamescope's: make from the PNP database
  # ("Lenovo Group Limited" for LEN) plus the EDID's model.
  gamescopeMode = pkgs.writeShellApplication {
    name = "gamescope-mode";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      file="''${XDG_CONFIG_HOME:-$HOME/.config}/gamescope/modes.cfg"
      screen="Lenovo Group Limited 27Q-11"
      mkdir -p "$(dirname "$file")"
      touch "$file"
      { grep -vF "$screen:" "$file" || true; } >"$file.new"
      echo "$screen:${dpMode}@144" >>"$file.new"
      mv "$file.new" "$file"
    '';
  };

  # `gamescope` for the session only: Jovian starts it as a bare `gamescope`
  # with -O '*',eDP-1, which ranks every external screen the same, so with both
  # displays connected it would take whichever it likes. This takes that one
  # argument and puts the mode's connector first ("<name>,*": that name, then
  # anything), reading the mode from console-mode's mode file. Any other
  # gamescope command line, a game's launch option included, passes through
  # untouched, and so does a session with no mode. It runs the next gamescope in
  # PATH, which is the cap_sys_nice wrapper Jovian's script wants.
  gamescopeOutput = pkgs.writeShellApplication {
    name = "gamescope";
    runtimeInputs = [pkgs.coreutils];
    text = ''
      mode_file="''${GAMESCOPE_OUTPUT_MODE_FILE:-/run/console-mode/mode}"
      mode="$(cat "$mode_file" 2>/dev/null || true)"
      case "$mode" in
        sim) want=${dp} ;;
        console) want=${hdmi} ;;
        *) want="" ;;
      esac

      self="$(readlink -f "$0")"
      real=""
      IFS=: read -r -a dirs <<<"$PATH"
      for d in "''${dirs[@]}"; do
        if [ -x "$d/gamescope" ] && [ "$(readlink -f "$d/gamescope")" != "$self" ]; then
          real="$d/gamescope"
          break
        fi
      done
      if [ -z "$real" ]; then
        echo "gamescope: no other gamescope in PATH" >&2
        exit 127
      fi

      args=()
      while [ "$#" -gt 0 ]; do
        if [ -n "$want" ] && { [ "$1" = -O ] || [ "$1" = --prefer-output ]; } && [ "''${2:-}" = '*,eDP-1' ]; then
          args+=("$1" "$want,*")
          shift 2
        else
          args+=("$1")
          shift
        fi
      done
      exec "$real" "''${args[@]}"
    '';
  };

  # Sets the default sink to the display that is on. Both displays' audio
  # sinks exist whatever the connector status says (the kernel keeps the ELD
  # of a forced-off output, measured 2026-12-29), so the choice is explicit:
  # the monitor's sink names it ("[27Q-11]"), the TV's is the other HDMI/DP
  # one. It waits for the sink, since the session's PipeWire is starting.
  audioDefault = pkgs.writeShellApplication {
    name = "audio-default";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
      pkgs.gnugrep
      pkgs.gnused
      pkgs.wireplumber
    ];
    text = ''
      tries="''${1:-20}"
      mode="$(cat /run/console-mode/mode 2>/dev/null || echo console)"
      pick() {
        timeout 2 wpctl status 2>/dev/null |
          awk '/Sinks:/{s=1;next} /Sources:/{s=0} s' |
          { grep -E "$1" || true; } |
          { grep -vE "$2" || true; } |
          head -n1 |
          sed -E 's/^[^0-9]*([0-9]+)\..*/\1/'
      }
      for _ in $(seq 1 "$tries"); do
        if [ "$mode" = sim ]; then
          id="$(pick '27Q-11' '^never$')"
          # The sink's description carries the monitor's name only when the
          # ELD does, and after the monitor was power-cycled on 2026-12-29 it
          # did not ("(HDMI 2)" with no "[27Q-11]"), so the name is a
          # preference, not a requirement: in sim mode the monitor is the only
          # output on, hence the only HDMI/DP sink.
          if [ -z "$id" ]; then
            id="$(pick 'HDMI/DP' '^never$')"
          fi
        else
          id="$(pick 'HDMI/DP' '27Q-11')"
        fi
        if [ -n "$id" ]; then
          wpctl set-default "$id"
          echo "audio-default: $mode mode, default sink $id"
          exit 0
        fi
        sleep 1
      done
      echo "audio-default: no sink for $mode mode within ''${tries}s" >&2
      exit 1
    '';
  };

  # Which units each unprivileged service may start. console-mode's own
  # entries come from its module.
  startable = {
    controller-wake = ["console-early"];
  };
in {
  config = {
    environment = {
      systemPackages = [displayOutput];

      etc = {
        # Sourced by Jovian's gamescope-session just after PATH is set, before
        # Gamescope and Steam start: the default sink follows the display that
        # is on (the monitor's speakers/headphones in sim mode, the TV
        # otherwise). Steam does not switch devices itself
        # (STEAM_DISABLE_AUDIO_DEVICE_SWITCHING=1 in Jovian's session).
        #
        # This runs inside gamescope-session.service's start, whose timeout is
        # 5 s (Type=notify). The sink can take longer than that to show up
        # right after a resume, and waiting for it here made the start time
        # out three times in a row on 2026-12-29, which console-mode rightly
        # took for a crash loop. So it waits 2 s here and, if the sink is
        # still missing, keeps trying for 20 s in the background.
        "jovian/gamescope-session/pre-start" = {
          text = ''
            export PATH="${gamescopeOutput}/bin:$PATH"
            ${lib.getExe gamescopeMode} || true
            ${pkgs.coreutils}/bin/timeout 3 ${lib.getExe audioDefault} 2 || { ${lib.getExe audioDefault} 20 & }
          '';
        };
      };
    };

    systemd = {
      services = {
        "display-output@" = {
          description = "Switch ixian's display outputs for the %i mode";
          # A deploy that changes this template must not restart its running
          # instances: the switch restarted display-output@sim while its own
          # reactivation had brought the display manager up, the helper
          # refused to switch outputs under a running session, and the deploy
          # ended with a failed unit (2026-12-29).
          restartIfChanged = false;
          stopIfChanged = false;
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe displayOutput} %i";
            TimeoutStartSec = 150;
          };
        };
      };
    };

    security = {
      polkit = {
        extraConfig = ''
          // ixian: which units each service may start (display-output@<mode>).
          // See machines/ixian/_display-output.nix.
          polkit.addRule(function (action, subject) {
            var allowed = ${builtins.toJSON startable};
            var modes = allowed[subject.user];
            if (action.id == "org.freedesktop.systemd1.manage-units" &&
                action.lookup("verb") == "start" &&
                modes !== undefined) {
              for (var i = 0; i < modes.length; i++) {
                if (action.lookup("unit") == "display-output@" + modes[i] + ".service") {
                  return polkit.Result.YES;
                }
              }
            }
          });
        '';
      };
    };
  };
}
