# Options — Attic binary cache (domain, port, ZFS).
{
  config,
  lib,
  ...
}: let
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "attic";
in {
  options = {
    homelab = {
      services = {
        attic = {
          enable = lib.mkEnableOption "Attic, a Nix binary cache server.";

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "cache.${config.networking.domain}";
            description = "Domain name of the cache.";
          };

          environmentFile = lib.mkOption {
            type = lib.types.path;
            description = "File setting ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64, the key that signs upload tokens.";
          };

          listenPort = registry.option lib.types.port;

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          zfs = zfsOpts {
            serviceName = "Attic";
            dataset = "cipool/ci/attic";
            properties = {
              # Attic has no size limit of its own.
              quota = "500G";
            };
          };
        };
      };
    };
  };

  # Set even where Attic is off: the options have no default.
  config = {
    homelab = {
      services = {
        attic = {
          listenPort = registry.entry.ports.http.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
