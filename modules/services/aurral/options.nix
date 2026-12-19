# Options — Aurral music discovery and playlist manager.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  # Stable's Aurral 3.2.0 no longer builds: a test in .tests/discovery/
  # mixes.test.ts pins NOW to 5 Nov 2026 but draws the mix cover against the
  # real clock, so the check phase fails on any rebuild past that window.
  # Unstable's 3.4.0 builds and is cached.
  unstablePkgs = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "aurral";
in {
  options = {
    homelab = {
      services = {
        aurral = {
          enable = lib.mkEnableOption "Aurral music discovery and playlist manager.";

          package = lib.mkPackageOption unstablePkgs "aurral" {};

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/aurral";
            description = "Directory for Aurral's database, settings, users, and jobs.";
          };

          mediaDir = lib.mkOption {
            type = lib.types.path;
            default = "/mnt/tank/media/library";
            description = "Shared media root that Aurral reads and writes.";
          };

          listenAddress = lib.mkOption {
            type = lib.types.str;
            default = "127.0.0.1";
            description = "Address on which Aurral listens behind Caddy.";
          };

          listenPort = registry.option lib.types.port;

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "aurral.${config.networking.domain}";
            description = "Public hostname for Aurral.";
          };

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          oidc = {
            enable = lib.mkEnableOption "Native OIDC authentication for Aurral.";

            issuer = lib.mkOption {
              type = lib.types.str;
              default = "https://auth.${config.networking.domain}/application/o/aurral/";
              description = "OIDC issuer URL for Aurral.";
            };

            clientId = lib.mkOption {
              type = lib.types.str;
              default = "aurral";
              description = "OIDC client ID for Aurral.";
            };

            adminUsers = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [];
              description = "OIDC usernames that receive the Aurral administrator role.";
            };
          };

          zfs = zfsOpts {
            serviceName = "Aurral";
            dataset = "dpool/tank/services/aurral";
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
        aurral = {
          listenPort = registry.entry.ports.http.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
