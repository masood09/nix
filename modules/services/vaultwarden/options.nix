# Options — Vaultwarden password manager (domain, port, OAuth, ZFS).
{
  config,
  lib,
  ...
}: let
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "vaultwarden";
in {
  options = {
    homelab = {
      services = {
        vaultwarden = {
          enable = lib.mkEnableOption "Whether to enable Vaultwarden.";

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "passwords.${config.networking.domain}";
            description = "Domain name for the Vaultwarden web interface.";
          };

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/vaultwarden/";
            description = "Directory for Vaultwarden persistent data.";
          };

          listenAddress = lib.mkOption {
            default = "127.0.0.1";
            type = lib.types.str;
            description = "Address for Vaultwarden to bind to. Defaults to loopback so a local reverse proxy can publish the service without exposing Vaultwarden directly.";
          };

          listenPort = registry.option lib.types.port;

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          openFirewall = lib.mkOption {
            default = false;
            type = lib.types.bool;
            description = "Whether to open the listen port in the firewall. Keep this disabled when Vaultwarden is only meant to be reachable through a local reverse proxy.";
          };

          oauth = {
            enable = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Whether to enable OAuth/OIDC SSO for Vaultwarden.";
            };

            providerHost = lib.mkOption {
              type = lib.types.str;
              default = "auth.${config.networking.domain}";
              description = "Hostname of the OAuth/OIDC provider.";
            };

            clientId = lib.mkOption {
              type = lib.types.str;
              default = "vaultwarden";
              description = "OAuth client ID for Vaultwarden.";
            };
          };

          zfs = zfsOpts {
            serviceName = "Vaultwarden";
            dataset = "dpool/tank/services/vaultwarden";
            properties = {
              logbias = "latency";
              recordsize = "16K";
              redundant_metadata = "most";
            };
          };
        };
      };
    };
  };

  # Set even where the service is off: the options have no default.
  config = {
    homelab = {
      services = {
        vaultwarden = {
          listenPort = registry.entry.ports.http.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
