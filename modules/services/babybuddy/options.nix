# Options — Baby Buddy child tracker (domain, port, ZFS, OAuth).
{
  config,
  lib,
  ...
}: let
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "babybuddy";
in {
  options = {
    homelab = {
      services = {
        babybuddy = {
          enable = lib.mkEnableOption "Whether to enable Baby Buddy.";

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "babybuddy.${config.networking.domain}";
            description = "Domain name for the Baby Buddy web interface.";
          };

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/babybuddy";
            description = "Directory for Baby Buddy data storage.";
          };

          listenAddress = lib.mkOption {
            default = "127.0.0.1";
            type = lib.types.str;
            description = "Address Baby Buddy listens on for HTTP requests.";
          };

          listenPort = registry.option lib.types.port;

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          zfs = zfsOpts {
            serviceName = "Baby Buddy";
            dataset = "dpool/tank/services/babybuddy";
            properties = {
              logbias = "latency";
              recordsize = "16K";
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
        babybuddy = {
          listenPort = registry.entry.ports.http.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
