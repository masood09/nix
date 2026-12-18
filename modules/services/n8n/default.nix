# n8n — workflow automation, wrapping the upstream nixpkgs `services.n8n`
# module with a static user, a ZFS dataset and a Caddy vhost. n8n's own login
# guards the UI (its OIDC SSO is an Enterprise feature). Nothing here limits
# who can reach the vhost: n8n.<domain> resolves to heartbeat's LAN address,
# which is what keeps it to the LAN and the tailnet.
{
  config,
  lib,
  pkgs,
  ...
}: let
  homelabCfg = config.homelab;
  cfg = homelabCfg.services.n8n;
  caddyEnabled = config.services.caddy.enable;

  # What the workflows' executeCommand nodes call: they render DOCX templates
  # with `node -` scripts that require() docxtemplater and pizzip.
  workflowTools = [
    pkgs.bash
    pkgs.gnugrep
    pkgs.nodejs
    pkgs.unzip
  ];

  persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};
  systemdHelpers = import ../../../lib/systemd-helpers.nix {inherit lib pkgs;};
  permSvc = systemdHelpers.mkPermissionService {
    name = "n8n";
    inherit (cfg) dataDir;
    user = "n8n";
    group = "n8n";
    mainServices = ["n8n"];
    zfs = {
      inherit (cfg.zfs) enable;
      datasetServiceName = "zfs-dataset-n8n";
    };
  };
in {
  imports = [
    ./options.nix
  ];

  config = lib.mkIf cfg.enable {
    homelab = {
      zfs = {
        datasets = {
          n8n = lib.mkIf cfg.zfs.enable {
            inherit (cfg.zfs) dataset properties;

            enable = true;
            mountpoint = cfg.dataDir;
            requiredBy = ["n8n.service"];

            restic = {
              inherit (cfg.zfs.restic) enable;
            };
          };
        };
      };
    };

    services = {
      n8n = {
        enable = true;

        environment = {
          N8N_ENCRYPTION_KEY_FILE = config.sops.secrets."n8n/encryption-key".path;

          N8N_LISTEN_ADDRESS = "127.0.0.1";
          N8N_PORT = cfg.listenPort;
          N8N_HOST = cfg.webDomain;
          N8N_PROTOCOL = "https";
          WEBHOOK_URL = "https://${cfg.webDomain}/";
          N8N_PROXY_HOPS = 1;

          # Code nodes run in a task runner n8n starts itself (upstream's
          # internal mode), with no shared token to keep in sops as the external
          # launcher would need. Internal mode has no switch for the Python
          # runner: n8n starts it only when python3 is on PATH, which
          # workflowTools leaves out, so Code nodes are JavaScript only.
          N8N_RUNNERS_BROKER_PORT = cfg.taskBrokerPort;

          # n8n 2.x excludes executeCommand by default; the workflows need it.
          NODES_EXCLUDE = "[]";

          # SQLite never shrinks on its own: deleted executions left the old
          # instance's database at 290 MB around 2 MB of data.
          DB_SQLITE_VACUUM_ON_STARTUP = true;

          N8N_PERSONALIZATION_ENABLED = false;
          N8N_TEMPLATES_ENABLED = false;
        };
      };

      caddy = lib.mkIf caddyEnabled {
        virtualHosts = {
          "${cfg.webDomain}" = {
            useACMEHost = config.networking.domain;

            extraConfig = ''
              reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
            '';
          };
        };
      };
    };

    users = {
      users = {
        n8n = {
          isSystemUser = true;
          group = "n8n";
          uid = cfg.userId;
          # The workflows' commands run under `bash -lc`, and a login shell
          # resets PATH from /etc/profile, keeping only the per-user profile
          # among the unit's own directories; the tools have to be there too.
          packages = workflowTools;
        };
      };

      groups = {
        n8n = {
          gid = cfg.groupId;
        };
      };
    };

    systemd = lib.mkMerge [
      permSvc.systemd
      {
        services = {
          n8n = {
            path = workflowTools;

            environment = {
              NODE_PATH = "${pkgs.n8n-docx-tools}/${pkgs.n8n-docx-tools.nodePath}";
            };

            # Static user instead of upstream's DynamicUser so the UID stays
            # stable across ZFS snapshot and restic restores.
            serviceConfig = {
              DynamicUser = lib.mkForce false;
              User = "n8n";
              Group = "n8n";
            };
          };
        };
      }
    ];

    environment = persistenceHelpers.mkPersistenceDirs {
      inherit homelabCfg;
      zfsEnable = cfg.zfs.enable;
      directories = [cfg.dataDir];
    };
  };
}
