# Options — Questarr video game manager (*arr-style, Podman container).
{
  config,
  lib,
  ...
}: let
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "questarr";
in {
  options = {
    homelab = {
      services = {
        questarr = {
          enable = lib.mkEnableOption "Questarr video game manager.";

          image = lib.mkOption {
            type = lib.types.str;
            # renovate: datasource=docker depName=ghcr.io/doezer/questarr
            default = "ghcr.io/doezer/questarr:v1.6.0";
            description = "Questarr container image.";
          };

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/questarr";
            description = "Directory for Questarr's SQLite database, config, keys, and backups (/app/data in the container).";
          };

          mediaDir = lib.mkOption {
            type = lib.types.path;
            default = "/mnt/tank/media";
            description = ''
              Media root mounted at the same path inside the container. It holds both
              downloads/ and library/, so imports from qBittorrent's questarr category into
              library/games can hardlink, and no Questarr path mappings are needed.
            '';
          };

          gamesDir = lib.mkOption {
            type = lib.types.path;
            default = "/mnt/tank/media/library/games";
            description = "Game library directory Questarr imports into.";
          };

          # Loopback only, behind Caddy.
          listenPort = registry.option lib.types.port;

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "questarr.${config.networking.domain}";
            description = "Public hostname for Questarr.";
          };

          # The container runs as this UID.
          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          environmentFile = lib.mkOption {
            type = lib.types.nullOr lib.types.path;
            default = null;
            description = ''
              Env file with JWT_SECRET, CREDENTIALS_ENCRYPTION_KEY (64 hex chars),
              IGDB_CLIENT_ID and IGDB_CLIENT_SECRET, typically a sops template.
            '';
          };

          zfs = zfsOpts {
            serviceName = "Questarr";
            dataset = "fpool/fast/services/questarr";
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
        questarr = {
          listenPort = registry.entry.ports.http.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
