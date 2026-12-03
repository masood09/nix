# Options — Matrix messaging (Synapse, MAS, LiveKit RTC, domains, ZFS).
{
  config,
  lib,
  ...
}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "matrix";

  # The RTC span is a single Allocation (50100-50200), so no option can hold it as
  # one Number: its ends are declared outside the helper, below.
  rtcRange = registry.entry.ports.livekitRtc.range;

  zfsDatasetOpts = lib.types.submodule (_: {
    options = {
      dataset = lib.mkOption {
        type = lib.types.str;
        description = "ZFS dataset name.";
      };

      properties = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = {};
        description = "ZFS properties to apply to the dataset.";
      };
    };
  });
in {
  options = {
    homelab = {
      services = {
        matrix = {
          rootDomain = lib.mkOption {
            type = lib.types.str;
            default = "chat.${config.networking.domain}";
            description = "Root domain for the Matrix deployment.";
          };

          openFirewall = lib.mkEnableOption "Whether to open ports in the firewall.";

          synapse = {
            enable = lib.mkEnableOption "Whether to enable Matrix Synapse.";
            enableCaddy = lib.mkEnableOption "Whether to enable local Caddy.";

            dataDir = lib.mkOption {
              type = lib.types.path;
              default = "/var/lib/matrix-synapse";
              description = "Directory for Matrix Synapse persistent data.";
            };

            mediaDir = lib.mkOption {
              type = lib.types.path;
              default = "/var/lib/matrix-synapse-media";
              description = "Directory for Matrix Synapse media storage.";
            };

            webDomain = lib.mkOption {
              type = lib.types.str;
              default = "chat.${config.homelab.services.matrix.rootDomain}";
              description = "Domain name for the Synapse web client.";
            };

            listenAddress = lib.mkOption {
              default = ["127.0.0.1"];
              type = lib.types.listOf lib.types.str;
              description = "Addresses for Synapse to bind to.";
            };

            listenPort = registry.option lib.types.port;

            metricsPort = registry.option lib.types.port;

            zfs = {
              enable = lib.mkEnableOption "Whether to store Matrix Synapse data on a ZFS dataset.";

              dataDir = lib.mkOption {
                type = zfsDatasetOpts;
                default = {
                  dataset = "fpool/fast/services/matrix-synapse";
                  properties = {
                    recordsize = "16K";
                    logbias = "latency";
                    redundant_metadata = "most";
                  };
                };
                description = "ZFS dataset configuration for Synapse data directory.";
              };

              mediaDir = lib.mkOption {
                type = zfsDatasetOpts;
                default = {
                  dataset = "dpool/tank/services/matrix-synapse-media";
                  properties = {
                    compression = "lz4";
                    recordsize = "1M";
                    logbias = "throughput";
                    redundant_metadata = "most";
                  };
                };
                description = "ZFS dataset configuration for Synapse media directory.";
              };
            };

            mas = {
              userId = registry.option lib.types.ints.u16;

              groupId = registry.option lib.types.ints.u16;

              http = {
                trusted_proxies = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = ["127.0.0.1"];
                  description = "Trusted proxy addresses for MAS.";
                };

                web = {
                  port = registry.option lib.types.port;

                  bindAddresses = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = ["127.0.0.1"];
                    description = "Addresses for the MAS web interface to bind to.";
                  };
                };

                health = {
                  port = registry.option lib.types.port;

                  bindAddresses = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = ["127.0.0.1"];
                    description = "Addresses for the MAS health endpoint to bind to.";
                  };
                };
              };
            };
          };

          rtc = {
            enable = lib.mkEnableOption "Whether to enable RTC services.";

            lk-jwt-service = {
              port = registry.option lib.types.port;
            };

            livekit = {
              bindAddress = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = ["127.0.0.1"];
                description = "Addresses for LiveKit to bind to.";
              };

              rtcExternalIP = lib.mkOption {
                type = lib.types.bool;
                default = false;
                description = "Whether to use an external IP for RTC traffic.";
              };

              ports = {
                port = registry.option lib.types.port;

                tcpPort = registry.option lib.types.port;

                # Outside the helper: identity matrix's livekitRtc Allocation is the
                # span, not either end, so the helper (which numbers one option with
                # one Number) has nothing to say about this pair. Both are set from
                # the row below and ./default.nix asserts they still carry it.
                rtcPortRangeStart = lib.mkOption {
                  type = lib.types.port;
                  description = "Start of the UDP port range for RTC traffic, the low end of identity matrix's livekitRtc Allocation in lib/registry.nix. Change the span there; a host needing a different span is a new identity.";
                };

                rtcPortRangeEnd = lib.mkOption {
                  type = lib.types.port;
                  description = "End of the UDP port range for RTC traffic, the high end of identity matrix's livekitRtc Allocation in lib/registry.nix. Change the span there; a host needing a different span is a new identity.";
                };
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
        matrix = {
          synapse = {
            listenPort = registry.entry.ports.http.number;
            metricsPort = registry.entry.ports.metrics.number;

            mas = {
              userId = registry.entry.uid.number;
              groupId = registry.gid;

              http = {
                web.port = registry.entry.ports.mas.number;
                health.port = registry.entry.ports.masHealth.number;
              };
            };
          };

          rtc = {
            "lk-jwt-service".port = registry.entry.ports.rtcJwt.number;

            livekit.ports = {
              port = registry.entry.ports.livekit.number;
              tcpPort = registry.entry.ports.livekitTcp.number;

              # At option-default priority, so a host's attempt to move an end reaches
              # ./default.nix's assertion, which names the row, rather than a merge
              # error naming two definitions.
              rtcPortRangeStart = lib.mkOptionDefault rtcRange.from;
              rtcPortRangeEnd = lib.mkOptionDefault rtcRange.to;
            };
          };
        };
      };
    };
  };
}
