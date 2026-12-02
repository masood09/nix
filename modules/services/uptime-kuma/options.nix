# Options — Uptime Kuma service monitor (domain, port, ZFS).
{
  config,
  lib,
  ...
}: let
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "uptime-kuma";
in {
  options = {
    homelab = {
      services = {
        uptime-kuma = {
          enable = lib.mkEnableOption "Whether to enable Uptime Kuma.";

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/uptime-kuma/";
            description = "Directory for Uptime Kuma data storage.";
          };

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "uptime.${config.networking.domain}";
            description = "Domain name for the Uptime Kuma web interface.";
          };

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          zfs = zfsOpts {
            serviceName = "Uptime Kuma";
            dataset = "rpool/root/var/lib/uptime-kuma";
            properties = {
              recordsize = "16K";
            };
            withRestic = true;
          };
        };
      };
    };
  };

  # Set even where the service is off: the options have no default.
  config = {
    homelab = {
      services = {
        uptime-kuma = {
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
