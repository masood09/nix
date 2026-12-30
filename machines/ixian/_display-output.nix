# Display outputs — at most one of ixian's two displays is on at a time.
#
#   state                 DisplayPort (monitor)   HDMI (TV, through the sync box)
#   boot, until startup   on                      off
#   idle, wake, inference left to the kernel      off
#   console mode          off                     on, 3840x2160 60 Hz
#   sim mode              on, 2560x1440 144 Hz    off
#
# "Off" is the kernel's forced connector status: amdgpu then reports the
# connector disconnected whether or not the display is powered, so Gamescope
# only ever sees the output a mode wants. Idle forces only the TV off and
# leaves DisplayPort as the kernel has it: with the monitor's output forced off
# at idle, the monitor did not come back after a suspend (its EDID read failed
# at the resume and never recovered, 2026-12-29), so DisplayPort is only forced
# off while console mode shows the TV. Whether forcing it was the cause is not
# established; it is what idle no longer does. `display-output <mode>` does the
# switching as root; units start it through the template below, and polkit
# lets the controller-wake listener start the console-early one (console-mode's own
# module grants it the rest). The session is never running while it switches
# (it refuses), and it waits for the wanted output to report connected with
# its full modes. Measured on 2026-12-29: after a connector is forced off, the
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
# 144 Hz mode. The "d" on the HDMI parameter keeps that output off from boot
# until the startup unit runs. VRR stays off until the monitor has been tried
# at 144 Hz (Steam's own switch).
#
# From a shell, to get a picture back:
#   sudo display-output rescue --force   (DisplayPort on, HDMI off)
#   sudo display-output console --force  (HDMI on, DisplayPort off)
{
  config,
  lib,
  pkgs,
  ...
}: let
  dp = "DP-2";
  hdmi = "HDMI-A-1";
  dpMode = "2560x1440";
  marker = config.homelab.services.strata.holdFile;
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
      if_idle=""
      case "''${2:-}" in
        --force) force=yes ;;
        --if-idle) if_idle=yes ;;
        "") ;;
        *) echo "usage: display-output idle|console|console-early|sim|rescue|status [--force|--if-idle]" >&2; exit 2 ;;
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

      off() {
        echo off >"$(connector "$1")/status"
      }

      # Hands a connector back to the kernel: ends a forced status and does
      # nothing if it was not forced, so no detect is provoked for nothing.
      release() {
        local f
        f="$(printf '%s\n' /sys/kernel/debug/dri/*/"$1"/force | head -n 1)"
        if [ -r "$f" ] && [ "$(cat "$f")" = unspecified ]; then
          return 0
        fi
        echo detect >"$(connector "$1")/status"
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
          echo "usage: display-output idle|console|console-early|sim|rescue|status [--force|--if-idle]" >&2
          exit 2
          ;;
      esac

      # After a boot or a resume: leave a running session's outputs alone.
      if [ -n "$if_idle" ] && [ -e ${lib.escapeShellArg marker} ]; then
        log "a mode is running; leaving the outputs alone"
        exit 0
      fi

      # Never while Gamescope runs: it would lose its output. The same mode
      # again is a no-op, so a restarted controller can re-assert it.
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
          off ${hdmi}
          release ${dp}
          record idle
          ;;
        console)
          off ${dp}
          if on ${hdmi} 90 hdmi; then
            record console
          else
            log "the TV did not report connected within 90 s; TV off, DisplayPort back to the kernel"
            off ${hdmi}
            release ${dp}
            record idle
            exit 1
          fi
          ;;
        console-early)
          # The controller gesture, before Home Assistant is asked to wake the
          # TV: HDMI has to be probing for the sync box to find a live input
          # 3, but the TV is not on yet, so nothing is waited for here.
          # console-mode's own console switch (once the sensor is on) waits.
          off ${dp}
          echo detect >"$(connector ${hdmi})/status"
          record console
          ;;
        sim)
          off ${hdmi}
          if on ${dp} 30 dp; then
            record sim
          else
            log "the monitor gave no EDID with ${dpMode} within 30 s; TV off, DisplayPort left to the kernel"
            release ${dp}
            record idle
            exit 1
          fi
          ;;
        rescue)
          off ${hdmi}
          if ! on ${dp} 20 dp; then
            log "the monitor gave no EDID with ${dpMode}; DisplayPort left on anyway"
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
    boot = {
      kernelParams = [
        "video=${hdmi}:3840x2160@60d"
      ];
    };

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

        # Boot leaves DisplayPort on (HDMI is off from the command line); this
        # runs once startup is done and keeps HDMI off, leaving DisplayPort as
        # it is.
        display-output-startup = {
          description = "TV output off once startup has finished";
          wantedBy = ["multi-user.target"];
          # Boot-time only: rerunning it in a deploy adds nothing.
          restartIfChanged = false;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${lib.getExe displayOutput} idle --if-idle";
          };
        };

        # The forced status may not survive suspend, so re-assert idle on
        # resume (a mode never suspends, so the guard rarely matters).
        display-output-resume = {
          description = "TV output off after a resume";
          wantedBy = ["post-resume.target"];
          restartIfChanged = false;
          after = ["post-resume.target"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe displayOutput} idle --if-idle";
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
