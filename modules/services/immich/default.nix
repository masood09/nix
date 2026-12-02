# Immich — self-hosted photo/video management with ML-powered search.
# Excludes generated thumbnails and encoded video from restic backups.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  homelabCfg = config.homelab;
  immichCfg = homelabCfg.services.immich;
  postgresqlEnabled = config.homelab.services.postgresql.enable;
  postgresqlBackupEnabled = config.homelab.services.postgresql.backup.enable;
  caddyEnabled = config.homelab.services.caddy.enable;
  resticEnabled = config.homelab.services.restic.enable;
  immichPackage = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.immich;

  # Identity immich's numbers: the web port the service serves and Caddy proxies,
  # the two OpenTelemetry metrics ports the scrape reads, and the
  # machine-learning port the server calls.
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "immich";

  persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};
  systemdHelpers = import ../../../lib/systemd-helpers.nix {inherit lib pkgs;};
  permSvc = systemdHelpers.mkPermissionService {
    name = "immich";
    inherit (immichCfg) dataDir;
    user = "immich";
    group = "immich";
    mode = "0750";
    mainServices = ["immich-server" "immich-machine-learning"];
    zfs = {
      inherit (immichCfg.zfs) enable;
      datasetServiceName = "zfs-dataset-immich";
    };
  };
in {
  imports = [
    ./alloy.nix
    ./options.nix
  ];

  config = lib.mkIf immichCfg.enable {
    assertions = [
      {
        assertion = postgresqlEnabled;
        message = "Immich requires PostgreSQL (homelab.services.postgresql.enable)";
      }
    ];
    # ZFS dataset for dataDir
    homelab = {
      zfs = {
        datasets = {
          immich = lib.mkIf immichCfg.zfs.enable {
            inherit (immichCfg.zfs) dataset properties;

            enable = true;
            mountpoint = immichCfg.dataDir;

            requiredBy = [
              "immich-server.service"
              "immich-machine-learning.service"
            ];

            restic = {
              enable = true;
            };
          };
        };
      };
    };

    services = {
      immich = {
        inherit (immichCfg) enable;

        # Immich 2.x is unsupported. Keep the NixOS 26.05 service wiring while
        # taking the supported Immich 3 package from the pinned unstable input.
        package = immichPackage;

        mediaLocation = immichCfg.dataDir;

        # The web port is the Registry's, not nixpkgs's default: it is what
        # Immich serves (`IMMICH_PORT`) and what the Caddy vhost below proxies.
        port = registry.entry.ports.http.number;

        # The server calls the machine-learning service on this port. nixpkgs
        # writes both ends as literals with no port option, so a normal-priority
        # definition would conflict as soon as the table differed: mkForce.
        environment = {
          IMMICH_MACHINE_LEARNING_URL = lib.mkForce "http://localhost:${toString registry.entry.ports.machineLearning.number}";
        };

        machine-learning = {
          environment = {
            IMMICH_PORT = lib.mkForce (toString registry.entry.ports.machineLearning.number);
          };
        };

        database = {
          enable = postgresqlEnabled;
          # nixos-26.05 removed database.enableVectors — pgvecto.rs is gone and
          # VectorChord is now always enabled by the immich module.
        };
      };

      restic = lib.mkIf (resticEnabled && immichCfg.zfs.enable) {
        backups = {
          backup = {
            exclude = [
              "/mnt/nightly_backup/immich/backups"
              "/mnt/nightly_backup/immich/encoded-video"
              "/mnt/nightly_backup/immich/thumbs"
            ];
          };
        };
      };

      caddy = lib.mkIf caddyEnabled {
        virtualHosts = {
          "${immichCfg.webDomain}" = {
            useACMEHost = config.networking.domain;
            extraConfig = ''
              reverse_proxy http://127.0.0.1:${toString config.services.immich.port}
            '';
          };
        };
      };

      postgresqlBackup = lib.mkIf (postgresqlEnabled && postgresqlBackupEnabled) {
        databases = [
          config.services.immich.database.name
        ];
      };
    };

    users = {
      users = {
        immich = {
          uid = immichCfg.userId;
        };
      };

      groups = {
        immich = {
          gid = immichCfg.groupId;
        };
      };
    };

    systemd = lib.mkMerge [
      permSvc.systemd
      {
        services = {
          # Enable Immich's OpenTelemetry Prometheus metrics. The ports are the
          # Registry's `metrics` and `microservicesMetrics` numbers for identity
          # immich, stated here so the listener and the scrape cannot drift apart
          # — both served by the immich-server process. Localhost/loopback scrape
          # only; not firewalled open. See modules/services/immich/alloy.nix.
          immich-server = {
            environment = {
              IMMICH_TELEMETRY_INCLUDE = "all";
              IMMICH_API_METRICS_PORT = toString registry.entry.ports.metrics.number;
              IMMICH_MICROSERVICES_METRICS_PORT = toString registry.entry.ports.microservicesMetrics.number;
            };
          };
        };
      }
    ];

    environment = persistenceHelpers.mkPersistenceDirs {
      inherit homelabCfg;
      zfsEnable = immichCfg.zfs.enable;
      directories = [immichCfg.dataDir];
    };
  };
}
