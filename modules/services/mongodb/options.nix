# Options — MongoDB document database (data dir, ZFS).
{lib, ...}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "mongodb";

  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
in {
  options = {
    homelab = {
      services = {
        mongodb = {
          enable = lib.mkEnableOption "Whether to enable MongoDB.";

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/mongodb";
            description = "Directory for MongoDB data storage.";
          };

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          zfs = zfsOpts {
            serviceName = "MongoDB";
            dataset = "fpool/fast/services/mongodb";
            properties = {
              logbias = "latency";
              recordsize = "32K";
              redundant_metadata = "most";
              primarycache = "metadata";
            };
            withRestic = true;
          };
        };
      };
    };
  };

  # The numbers are defined whatever the service is doing on this host, so a host
  # that disables MongoDB still says which account it would run as.
  config = {
    homelab = {
      services = {
        mongodb = {
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
