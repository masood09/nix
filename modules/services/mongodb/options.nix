# Options — MongoDB document database (data dir, ZFS).
{
  config,
  lib,
  ...
}: let
  # Ports and service ids are allocated by the fleet table. (docs/adr/0001)
  slot = config.homelab.registry.services.mongodb;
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

          userId = lib.mkOption {
            default = slot.id;
            type = lib.types.ints.u16;
            description = "UID for the MongoDB service user.";
          };

          groupId = lib.mkOption {
            default = slot.id;
            type = lib.types.ints.u16;
            description = "GID for the MongoDB service group.";
          };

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
}
