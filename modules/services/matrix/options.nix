# Options — Matrix messaging (Synapse, MAS, LiveKit RTC, domains, ZFS).
{
  config,
  lib,
  ...
}: let
  # Ports and service ids are allocated by the fleet table. (docs/adr/0001)
  slot = config.homelab.registry.services.matrix;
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

            listenPort = lib.mkOption {
              default = slot.synapse.listen.port;
              type = lib.types.port;
              description = "Port for the Synapse HTTP listener.";
            };

            metricsPort = lib.mkOption {
              default = slot.synapse.metrics.port;
              type = lib.types.port;
              description = "Localhost-only port for the Synapse Prometheus metrics listener (/_synapse/metrics).";
            };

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
              userId = lib.mkOption {
                default = slot.synapse.mas.id;
                type = lib.types.ints.u16;
                description = "UID for the Matrix Authentication Service user.";
              };

              groupId = lib.mkOption {
                default = slot.synapse.mas.id;
                type = lib.types.ints.u16;
                description = "GID for the Matrix Authentication Service group.";
              };

              http = {
                trusted_proxies = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = ["127.0.0.1"];
                  description = "Trusted proxy addresses for MAS.";
                };

                web = {
                  port = lib.mkOption {
                    type = lib.types.port;
                    default = slot.synapse.mas.web.port;
                    description = "Port for the MAS web interface.";
                  };

                  bindAddresses = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = ["127.0.0.1"];
                    description = "Addresses for the MAS web interface to bind to.";
                  };
                };

                health = {
                  port = lib.mkOption {
                    type = lib.types.port;
                    default = slot.synapse.mas.health.port;
                    description = "Port for the MAS health check endpoint.";
                  };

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
              port = lib.mkOption {
                type = lib.types.port;
                default = slot.rtc.lkJwtService.listen.port;
                description = "Port for the LiveKit JWT service.";
              };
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
                port = lib.mkOption {
                  type = lib.types.port;
                  default = slot.rtc.livekit.listen.port;
                  description = "Main LiveKit server port.";
                };

                tcpPort = lib.mkOption {
                  type = lib.types.port;
                  default = slot.rtc.livekit.tcp.port;
                  description = "LiveKit TCP port for RTC traffic.";
                };

                rtcPortRangeStart = lib.mkOption {
                  type = lib.types.port;
                  default = slot.rtc.livekit.rtcRange.start.port;
                  description = "Start of the UDP port range for RTC traffic.";
                };

                rtcPortRangeEnd = lib.mkOption {
                  type = lib.types.port;
                  default = slot.rtc.livekit.rtcRange.end.port;
                  description = "End of the UDP port range for RTC traffic.";
                };
              };
            };
          };
        };
      };
    };
  };
}
