# Attic — Nix binary cache, behind Caddy. Downloads are public to whoever can
# reach it, uploads need a token. First-time setup: setup.org.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  homelabCfg = config.homelab;
  cfg = homelabCfg.services.attic;
  persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};

  # Upstream's StateDirectory, which it doesn't let a host change.
  dataDir = "/var/lib/atticd";
in {
  imports = [
    ./options.nix
  ];

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = homelabCfg.services.postgresql.enable && homelabCfg.services.caddy.enable;
        message = "homelab.services.attic needs homelab.services.postgresql and homelab.services.caddy.";
      }
    ];

    homelab = {
      zfs = {
        datasets = {
          attic = lib.mkIf cfg.zfs.enable {
            inherit (cfg.zfs) dataset properties;

            enable = true;
            mountpoint = dataDir;
            requiredBy = ["atticd.service"];
          };
        };
      };
    };

    services = {
      atticd = {
        inherit (cfg) environmentFile;

        enable = true;
        # Pinned when stable's was from September 2025. 26.11 stable matches
        # unstable (0-unstable-2026-07-06), so this override can go.
        package = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.attic-server;

        settings = {
          listen = "127.0.0.1:${toString cfg.listenPort}";
          allowed-hosts = [cfg.webDomain];
          api-endpoint = "https://${cfg.webDomain}/";

          # Peer login. Without a user in the URL, Attic logs in as "anonymous".
          database = {
            url = "postgresql:///atticd?host=/run/postgresql&user=atticd";
          };

          garbage-collection = {
            # Counted from the first upload or the last download, whichever is later.
            default-retention-period = "3 months";
          };
        };
      };

      caddy = {
        virtualHosts = {
          "${cfg.webDomain}" = {
            useACMEHost = config.networking.domain;
            extraConfig = ''
              reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
            '';
          };
        };
      };

      postgresql = {
        ensureDatabases = ["atticd"];

        ensureUsers = [
          {
            name = "atticd";
            ensureDBOwnership = true;
          }
        ];
      };
    };

    systemd = {
      services = {
        atticd = {
          serviceConfig = {
            # With DynamicUser, systemd keeps the state under /var/lib/private
            # and can't move the dataset mounted at dataDir there.
            DynamicUser = lib.mkForce false;
          };
        };
      };
    };

    users = {
      users = {
        atticd = {
          isSystemUser = true;
          group = "atticd";
          uid = cfg.userId;
        };
      };

      groups = {
        atticd = {
          gid = cfg.groupId;
        };
      };
    };

    environment = persistenceHelpers.mkPersistenceDirs {
      inherit homelabCfg;
      zfsEnable = cfg.zfs.enable;
      directories = [dataDir];
    };
  };
}
