# Options — Headscale mesh VPN (domain, ports, OIDC, Headplane UI, ZFS).
{
  config,
  lib,
  ...
}: let
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "headscale";
in {
  options = {
    homelab = {
      services = {
        headscale = {
          enable = lib.mkEnableOption "Whether to enable Headscale.";

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/headscale/";
            description = "Directory for Headscale data storage.";
          };

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "headscale.${config.networking.domain}";
            description = "Domain name for the Headscale web interface.";
          };

          metricsPort = registry.option lib.types.port;

          oidc = {
            enable = lib.mkEnableOption "Whether to enable OIDC.";

            issuer = lib.mkOption {
              type = lib.types.str;
              default = "https://auth.${config.networking.domain}/application/o/headscale/";
              description = "OIDC issuer URL for Headscale authentication.";
            };

            clientId = lib.mkOption {
              type = lib.types.str;
              default = "headscale";
              description = "OIDC client ID for Headscale authentication.";
            };
          };

          headplane = {
            enable = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Whether to enable the Headplane admin UI for Headscale.";
            };

            dataDir = lib.mkOption {
              type = lib.types.path;
              default = "/var/lib/headplane/";
              description = "Directory for Headplane data storage.";
            };

            port = registry.option lib.types.port;

            zfs = zfsOpts {
              serviceName = "Headplane";
              dataset = "rpool/root/var/lib/headplane";
              properties = {
                logbias = "latency";
                recordsize = "16K";
                redundant_metadata = "most";
              };
              withRestic = true;
            };
          };

          zfs = zfsOpts {
            serviceName = "Headscale";
            dataset = "rpool/root/var/lib/headscale";
            properties = {
              logbias = "latency";
              recordsize = "16K";
              redundant_metadata = "most";
            };
            withRestic = true;
          };
        };
      };
    };
  };

  # Set even where Headscale is off: the options have no default.
  config = {
    homelab = {
      services = {
        headscale = {
          metricsPort = registry.entry.ports.metrics.number;
          headplane = {
            port = registry.entry.ports.headplane.number;
          };
        };
      };
    };
  };
}
