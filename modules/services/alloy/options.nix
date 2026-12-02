# Options — Alloy telemetry agent (Loki log shipping, systemd drop rules).
{lib, ...}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "alloy";

  dropRuleType = lib.types.submodule (_: {
    options = {
      name = lib.mkOption {
        type = lib.types.str;
        description = "Human-friendly name for the rule (comment only).";
        example = "authentik: drop metrics 200";
      };

      unit = lib.mkOption {
        type = lib.types.str;
        description = "Systemd unit label to match (e.g. podman-ittools.service).";
        example = "podman-ittools.service";
      };

      expression = lib.mkOption {
        type = lib.types.str;
        description = "RE2 regex to match against the raw log line (MESSAGE).";
        example = ".*\"GET / HTTP/[^\"]+\" 200 .*\"Uptime-Kuma/.*";
      };
    };
  });
in {
  options = {
    homelab = {
      services = {
        alloy = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable Grafana Alloy.
            '';
          };

          textfileDir = lib.mkOption {
            default = "/var/lib/alloy-textfile";
            type = lib.types.path;
            description = ''
              Directory the unix exporter's textfile collector reads `*.prom`
              files from. Anything dropped here is scraped and shipped to
              Prometheus, which is how batch jobs report on themselves.

              Must be kept in sync with the literal path in
              `prometheus-node-exporter.alloy`, which is a static file.
            '';
          };

          flakeCommitTimestamp = lib.mkOption {
            default = null;
            type = lib.types.nullOr lib.types.int;
            description = ''
              Unix timestamp of the flake's last commit (`self.lastModified`),
              set from `flake.nix` at eval time — NixOS has no built-in
              equivalent to `system.configurationRevision` for this. Read by
              the auto-upgrade-status textfile collector to report how stale
              the deployed configuration is without a live git call from
              every host.
            '';
          };

          # Alloy pins a static account (./default.nix overrides the upstream
          # module's DynamicUser) so the number stays the same across reboots and
          # on every host that runs the agent.
          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          loki = {
            systemd = {
              dropEnable = lib.mkOption {
                type = lib.types.bool;
                default = true;
                description = "Enable the systemd_drop Loki pipeline (noise filtering).";
              };

              dropRules = lib.mkOption {
                type = lib.types.listOf dropRuleType;
                default = [];
                description = ''
                  List of log drop rules rendered into a `loki.process "systemd_drop"` pipeline.

                  Each rule becomes: stage.match { selector = "..."; stage.drop { expression = "..." } }
                '';
              };
            };
          };
        };
      };
    };
  };

  # The numbers are defined whatever the agent is doing on this host, so a host
  # that disables Alloy still says which account it would run as.
  config = {
    homelab = {
      services = {
        alloy = {
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
