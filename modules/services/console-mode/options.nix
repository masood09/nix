# Options — console-mode: gaming vs inference on a shared GPU, following a
# Home Assistant binary_sensor.
{
  config,
  lib,
  ...
}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "console-mode";
in {
  options = {
    homelab = {
      services = {
        console-mode = {
          enable = lib.mkEnableOption ''
            switching the host between gaming mode (the Steam session runs,
            Strata is stopped and held) and inference mode (the Steam session
            is stopped, Strata runs), following a Home Assistant
            binary_sensor'';

          homeAssistant = {
            url = lib.mkOption {
              type = lib.types.str;
              default = "https://home.${config.networking.domain}";
              defaultText = lib.literalExpression ''"https://home.''${config.networking.domain}"'';
              description = "Base URL of Home Assistant; the REST API is under /api.";
            };

            entity = lib.mkOption {
              type = lib.types.strMatching "binary_sensor\\.[a-z0-9_]+";
              default = "binary_sensor.${config.networking.hostName}_gaming";
              defaultText = lib.literalExpression ''"binary_sensor.''${config.networking.hostName}_gaming"'';
              description = ''
                Entity whose state decides the mode: "on" is gaming, "off" is
                inference. Any other state (unavailable, unknown), and any
                failure to read it, leaves the mode as it is.
              '';
            };

            headerFile = lib.mkOption {
              type = lib.types.str;
              example = lib.literalExpression ''config.sops.templates."console-mode-ha.header".path'';
              description = ''
                File holding the whole header line
                `Authorization: Bearer <long-lived token>`, readable by the
                console-mode user. curl reads it with `-H @file`, so the token
                never appears in argv or the environment. A file holding only
                the bare token would send an invalid header.
              '';
            };
          };

          interval = lib.mkOption {
            type = lib.types.ints.between 1 300;
            default = 5;
            description = "Seconds between Home Assistant polls.";
          };

          inferenceDelay = lib.mkOption {
            type = lib.types.ints.unsigned;
            default = 120;
            description = ''
              Seconds the entity must stay off before inference mode is
              applied; the delay keeps quick input flips from costing a model
              load each.
            '';
          };

          startStrataAfterGaming = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = ''
              Whether leaving gaming mode starts Strata. Turn it off on a host
              that suspends when idle: a model load right before the suspend
              is wasted, and the idle service starts Strata on the next wake.
              Inference mode at startup (boot, a deploy) still starts Strata.
            '';
          };

          gamingDelay = lib.mkOption {
            type = lib.types.ints.unsigned;
            default = 10;
            description = ''
              Seconds the entity must stay on before gaming mode is applied.
              A brief "on" (the sync box jumping to ixian's input while ixian
              wakes, until Home Assistant puts it back) would otherwise stop
              Strata mid-request. Polls are `interval` apart, so the real wait
              is up to one interval longer. 0 applies gaming mode at once.
            '';
          };

          sim = {
            requestFile = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              example = "/run/console-mode/sim";
              description = ''
                A file whose existence means "sim mode": the Steam session runs
                whatever Home Assistant says, and Home Assistant's "off" never
                stops it. Whoever creates the file owns removing it. While
                console mode is running the file is ignored and logged, so a
                running game is never killed by the other trigger; when it is
                removed the mode follows Home Assistant again at once, without
                the usual delays. The module reads it; it never writes it.
                null disables sim mode.
              '';
            };
          };

          outputs = {
            unitPrefix = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              example = "display-output@";
              description = ''
                Prefix of a template unit that switches the display outputs:
                `<prefix>idle.service`, `<prefix>console.service`,
                `<prefix>sim.service` and `<prefix>rescue.service`. They run
                before the session starts (after it has stopped) and block until
                the output reports connected; one that fails leaves the session
                down and the mode is retried. null leaves the outputs alone.
              '';
            };

            stateFile = lib.mkOption {
              type = lib.types.str;
              default = "/run/display-output/state";
              description = ''
                File the output unit writes as `<mode> <epoch seconds>`. An
                output left on for graceSeconds in inference mode (a gesture
                whose Home Assistant call never produced game mode) is
                switched back to idle.
              '';
            };

            graceSeconds = lib.mkOption {
              type = lib.types.ints.positive;
              default = 240;
              description = ''
                Seconds an output may stay on without gaming mode. It has to
                cover Home Assistant waking the TV and switching its input, which
                can take over two minutes.
              '';
            };
          };

          crashLoop = {
            count = lib.mkOption {
              type = lib.types.ints.unsigned;
              default = 0;
              description = ''
                A session that starts this many times within `seconds` (the
                display manager relogs a crashed Steam session in place) is
                treated as a crash loop: the session is stopped, the outputs go
                to rescue and the mode is held until its trigger ends. 0
                disables the check.
              '';
            };

            seconds = lib.mkOption {
              type = lib.types.ints.positive;
              default = 300;
              description = "Window for the crash loop count.";
            };
          };

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;
        };
      };
    };
  };

  # Set even where the service is off: the options have no default.
  config = {
    homelab = {
      services = {
        console-mode = {
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
