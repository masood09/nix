# Options — Home Assistant container (domain, port, firewall, storage, ZFS).
{
  config,
  lib,
  ...
}: let
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "home-assistant";
in {
  options = {
    homelab = {
      services = {
        home-assistant = {
          enable = lib.mkEnableOption "Whether to enable Home Assistant.";

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "home.${config.networking.domain}";
            description = "Domain name for the Home Assistant web interface (Caddy vhost).";
          };

          dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/home-assistant";
            description = "Directory mounted as the container's /config.";
          };

          # Home Assistant's own HTTP port must be set to match in its UI
          # (Settings > System > Network > HTTP server); it cannot be set from
          # YAML since 2026.8.
          listenPort = registry.option lib.types.port;

          openFirewall = lib.mkOption {
            default = false;
            type = lib.types.bool;
            description = "Whether to open the LAN discovery ports: mDNS (udp) and HomeKit (tcp), at the numbers the Registry holds for the home-assistant identity.";
          };

          firewallInterfaces = lib.mkOption {
            default = [];
            type = lib.types.listOf lib.types.str;
            example = ["enp1s0f1"];
            description = "Interfaces to open the discovery ports on. Empty means every interface.";
          };

          zfs = zfsOpts {
            serviceName = "Home Assistant";
            dataset = "dpool/tank/services/home-assistant";
            properties = {
              logbias = "latency";
              recordsize = "16K";
            };
            withRestic = true;
          };
        };
      };
    };
  };

  # Set even where the service is off: the option has no default.
  config = {
    homelab = {
      services = {
        home-assistant = {
          listenPort = registry.entry.ports.http.number;
        };
      };
    };
  };
}
