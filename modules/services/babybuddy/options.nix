# Options — Baby Buddy child tracker (domain, port, ZFS, OAuth).
{
  config,
  lib,
  ...
}: let
  # Ports and service ids are allocated by the fleet table. (docs/adr/0001)
  slot = config.homelab.registry.services.babybuddy;
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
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

          listenPort = lib.mkOption {
            default = slot.listen.port;
            type = lib.types.port;
            description = "Port Baby Buddy listens on for HTTP requests.";
          };

          userId = lib.mkOption {
            default = slot.id;
            type = lib.types.ints.u16;
            description = "UID for the Baby Buddy service user.";
          };

          groupId = lib.mkOption {
            default = slot.id;
            type = lib.types.ints.u16;
            description = "GID for the Baby Buddy service group.";
          };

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
}
