# Options — Immich photo management (domain, port, ZFS, OAuth).
{
  config,
  lib,
  ...
}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "immich";

  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
in {
  options = {
    homelab = {
      services = {
        immich = {
          enable = lib.mkEnableOption "Whether to enable Immich.";

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/immich";
            description = "Directory for Immich data storage.";
          };

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "photos.${config.networking.domain}";
            description = "Domain name for the Immich web interface.";
          };

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          zfs = zfsOpts {
            serviceName = "Immich";
            dataset = "dpool/tank/services/immich";
            properties = {
              compression = "lz4";
              recordsize = "1M";
            };
            withRestic = true;
          };
        };
      };
    };
  };

  # The numbers are defined whatever the service is doing on this host, so a host
  # that disables Immich still says which account it would run as.
  config = {
    homelab = {
      services = {
        immich = {
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
