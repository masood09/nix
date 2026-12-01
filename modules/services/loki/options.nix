# Options — Loki log aggregation (domain, port, retention periods, ZFS).
{
  config,
  lib,
  ...
}: let
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "loki";
in {
  options = {
    homelab = {
      services = {
        loki = {
          enable = lib.mkEnableOption "Whether to enable Loki.";

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "loki.${config.networking.domain}";
            description = "Domain name for the Loki web interface.";
          };

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/loki/";
            description = "Directory for Loki data storage.";
          };

          listenAddress = lib.mkOption {
            default = "127.0.0.1";
            type = lib.types.str;
            description = "Address Loki listens on for HTTP requests.";
          };

          listenPort = registry.option lib.types.port;

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          retentionPeriod = {
            default = lib.mkOption {
              type = lib.types.str;
              default = "240h"; # 10d
              description = "Default log retention period for streams without a specific level.";
            };

            debug = lib.mkOption {
              type = lib.types.str;
              default = "24h"; # 1d
              description = "Retention period for debug-level log streams.";
            };

            info = lib.mkOption {
              type = lib.types.str;
              inherit (config.homelab.services.loki.retentionPeriod) default;
              description = "Retention period for info-level log streams.";
            };

            warn = lib.mkOption {
              type = lib.types.str;
              default = "720h"; # 30d
              description = "Retention period for warn-level log streams.";
            };

            error = lib.mkOption {
              type = lib.types.str;
              default = "1440h"; # 60d
              description = "Retention period for error-level log streams.";
            };
          };

          zfs = zfsOpts {
            serviceName = "Loki";
            dataset = "dpool/tank/services/loki";
            properties = {
              logbias = "latency";
              recordsize = "16K";
              primarycache = "metadata";
            };
          };
        };
      };
    };
  };

  # Set even where the service is off: the options have no default.
  config = {
    homelab = {
      services = {
        loki = {
          listenPort = registry.entry.ports.http.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
