# Options — OpenCloud file sync (domain, port, ZFS, OAuth).
{
  config,
  lib,
  ...
}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "opencloud";
in {
  options = {
    homelab = {
      services = {
        opencloud = {
          enable = lib.mkEnableOption "Whether to enable Open Cloud.";

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "cloud.${config.networking.domain}";
            description = "Domain name for the OpenCloud web interface.";
          };

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/opencloud";
            description = "Directory for OpenCloud data storage.";
          };

          logLevel = lib.mkOption {
            type = lib.types.enum [
              "debug"
              "info"
              "warning"
              "error"
            ];

            default = "info";
            description = "Log verbosity level for OpenCloud.";
          };

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          port = registry.option lib.types.port;

          oidc = {
            clientId = lib.mkOption {
              type = lib.types.str;
              default = "OpenCloud";
              description = "OIDC client ID for OpenCloud authentication.";
            };

            idpDomain = lib.mkOption {
              type = lib.types.str;
              default = "auth.${config.networking.domain}";
              description = "Domain of the OIDC identity provider.";
            };
          };

          collabora = {
            # The Allocation is the port the host publishes; Collabora listens on 9980
            # inside the container, which the table's note records instead of numbering
            # as an Allocation of its own.
            port = registry.option lib.types.port;
          };

          wopi = {
            port = registry.option lib.types.port;
          };

          metrics = {
            # The opencloud container's own debug address (9205) on a second published
            # port, so the table holds no separate process for it.
            port = registry.option lib.types.port;
          };

          zfs = {
            enable = lib.mkEnableOption "Whether to create ZFS datasets for OpenCloud data/meta.";

            rootDataset = lib.mkOption {
              type = lib.types.str;
              default = "fpool/fast/services/opencloud";
              description = "ZFS dataset for the OpenCloud root data directory.";
            };

            etcDataset = lib.mkOption {
              type = lib.types.str;
              default = "fpool/fast/services/opencloud-etc";
              description = "ZFS dataset for OpenCloud configuration data.";
            };

            idmDataset = lib.mkOption {
              type = lib.types.str;
              default = "fpool/fast/services/opencloud-idm";
              description = "ZFS dataset for OpenCloud identity management data.";
            };

            natsDataset = lib.mkOption {
              type = lib.types.str;
              default = "fpool/fast/services/opencloud-nats";
              description = "ZFS dataset for OpenCloud NATS message queue data.";
            };

            searchDataset = lib.mkOption {
              type = lib.types.str;
              default = "fpool/fast/services/opencloud-search";
              description = "ZFS dataset for OpenCloud search index data.";
            };

            storageMetaDataset = lib.mkOption {
              type = lib.types.str;
              default = "fpool/fast/services/opencloud-storage-meta";
              description = "ZFS dataset for OpenCloud storage metadata.";
            };

            storageOCMDataset = lib.mkOption {
              type = lib.types.str;
              default = "fpool/fast/services/opencloud-storage-ocm";
              description = "ZFS dataset for OpenCloud OCM (Open Cloud Mesh) federation storage.";
            };

            storageUserDataset = lib.mkOption {
              type = lib.types.str;
              default = "dpool/tank/services/opencloud-storage-user";
              description = "ZFS dataset for OpenCloud user file storage.";
            };

            etcProperties = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              description = "ZFS properties for the etc dataset.";

              default = {
                recordsize = "16K";
                logbias = "latency";
              };
            };

            idmProperties = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              description = "ZFS properties for the IDM dataset.";

              default = {
                recordsize = "16K";
                logbias = "latency";
              };
            };

            natsProperties = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              description = "ZFS properties for the NATS dataset.";

              default = {
                recordsize = "16K";
                logbias = "latency";
                primarycache = "all";
              };
            };

            searchProperties = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              description = "ZFS properties for the search dataset.";

              default = {
                recordsize = "32K";
                primarycache = "all";
              };
            };

            storageMetaProperties = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              description = "ZFS properties for the storage metadata dataset.";

              default = {
                recordsize = "16K";
                logbias = "latency";
              };
            };

            storageOCMProperties = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              description = "ZFS properties for the OCM storage dataset.";

              default = {
                recordsize = "16K";
                logbias = "latency";
              };
            };

            storageUserProperties = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              description = "ZFS properties for the user file storage dataset.";

              default = {
                compression = "lz4";
                recordsize = "1M";
                primarycache = "all";
              };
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
        opencloud = {
          port = registry.entry.ports.http.number;
          collabora.port = registry.entry.ports.collabora.number;
          wopi.port = registry.entry.ports.wopi.number;
          metrics.port = registry.entry.ports.metrics.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
