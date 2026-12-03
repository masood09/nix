# Options — Garage S3-compatible object storage (ports, domain, ZFS).
{
  config,
  lib,
  ...
}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "garage";
in {
  options = {
    homelab = {
      services = {
        garage = {
          enable = lib.mkEnableOption "Whether to enable Garage S3 (GarageHQ).";

          logLevel = lib.mkOption {
            type = lib.types.str;
            default = "info";
            description = "Log verbosity level for Garage.";
          };

          replicationFactor = lib.mkOption {
            type = lib.types.int;
            default = 1;
            description = "Number of copies of each data block to store across the cluster.";
          };

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "s3.${config.networking.domain}";
            description = "Public S3 API hostname (for reverse proxy / TLS).";
          };

          metaDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/garage_meta";
            description = "Directory for Garage metadata storage.";
          };

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/garage_data";
            description = "Directory for Garage object data storage.";
          };

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          rpc = {
            listenAddress = lib.mkOption {
              type = lib.types.str;
              default = "127.0.0.1";
              description = "Address for the Garage RPC server to bind to.";
            };

            port = registry.option lib.types.port;

            # Not Registry-backed: it names the address to advertise as well as the
            # port, so it holds a string rather than the single Number a
            # Registry-backed option carries. Its port is therefore read from the
            # table's rpc Allocation instead of written out, so it cannot drift from
            # the port the module binds.
            publicAddress = lib.mkOption {
              type = lib.types.str;
              default = "127.0.0.1:${toString registry.entry.ports.rpc.number}";
              description = "Public address advertised to other Garage nodes, on the port identity garage's rpc Allocation holds (lib/registry.nix).";
            };
          };

          s3 = {
            listenAddress = lib.mkOption {
              type = lib.types.str;
              default = "127.0.0.1";
              description = "Address for the S3 API server to bind to.";
            };

            port = registry.option lib.types.port;

            region = lib.mkOption {
              type = lib.types.str;
              default = "homelab";
              description = "S3 region name for this Garage cluster.";
            };
          };

          admin = {
            listenAddress = lib.mkOption {
              type = lib.types.str;
              default = "127.0.0.1";
              description = "Address for the Garage admin API to bind to.";
            };
            # Also serves /metrics, which is why ./alloy.nix scrapes it and the
            # table holds no separate metrics Allocation for Garage.
            port = registry.option lib.types.port;
          };

          # Core garage config
          dbEngine = lib.mkOption {
            type = lib.types.str;
            default = "sqlite";
            description = "Garage db engine (e.g. sqlite, lmdb).";
          };

          zfs = {
            enable = lib.mkEnableOption "Whether to create ZFS datasets for Garage data/meta.";

            datasetMeta = lib.mkOption {
              type = lib.types.str;
              default = "fpool/fast/services/garage_meta";
              description = "ZFS dataset for Garage metadata storage.";
            };

            datasetData = lib.mkOption {
              type = lib.types.str;
              default = "dpool/tank/services/garage_data";
              description = "ZFS dataset for Garage object data storage.";
            };

            propertiesMeta = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              default = {
                recordsize = "16K";
                logbias = "latency";
              };
              description = "ZFS properties for metadata dataset (small random IO).";
            };

            propertiesData = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              default = {
                compression = "lz4";
                recordsize = "1M";
                logbias = "throughput";
              };
              description = "ZFS properties for data dataset (large objects).";
            };
          };
        };
      };
    };
  };

  # Defined wherever the module is imported, enabled or not: the Registry-backed
  # options have no default, and lib/registry-option-check.nix judges the options of
  # a disabled service too.
  config = {
    homelab = {
      services = {
        garage = {
          s3.port = registry.entry.ports.s3.number;
          rpc.port = registry.entry.ports.rpc.number;
          admin.port = registry.entry.ports.admin.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
