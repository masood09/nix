# Options — heartbeat-only Minecraft stack backed by nix-minecraft.
{
  config,
  lib,
  ...
}: let
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "minecraft";
in {
  options = {
    homelab = {
      services = {
        minecraft = {
          enable = lib.mkEnableOption "Whether to enable the Minecraft server stack on heartbeat.";

          # Velocity's public listener, which is also the only port the firewall
          # opens, and the Fabric server's own listener, which Velocity proxies
          # to on loopback.
          velocityPort = registry.option lib.types.port;

          foreverPort = registry.option lib.types.port;

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          openFirewall = lib.mkOption {
            default = false;
            type = lib.types.bool;
            description = "Whether to open the public Minecraft proxy port in the firewall.";
          };

          hostDomain = lib.mkOption {
            default = "minecraft.${config.networking.domain}";
            type = lib.types.str;
            description = "Base domain for Velocity forced-host routing. Server names are prefixed to this domain.";
          };

          zfs = zfsOpts {
            serviceName = "Minecraft";
            dataset = "fpool/fast/services/minecraft";
            properties = {
              recordsize = "128K";
              redundant_metadata = "most";
            };
          };
        };
      };
    };
  };

  # Defined wherever the module is imported, enabled or not: the table is the only
  # source of these numbers, and ./default.nix reads them back. The uid is `assigned`
  # in the service Block, so its group takes the same number.
  config = {
    homelab = {
      services = {
        minecraft = {
          velocityPort = registry.entry.ports.velocity.number;
          foreverPort = registry.entry.ports.forever.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
