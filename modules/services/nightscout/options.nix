# Options — Nightscout CGM dashboard (domain, port, title).
{
  config,
  lib,
  ...
}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "nightscout";
in {
  options = {
    homelab = {
      services = {
        nightscout = {
          enable = lib.mkEnableOption "Whether to enable Nightscout.";

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "nightscout.${config.networking.domain}";
            description = "Domain name for the Nightscout web interface.";
          };

          listenAddress = lib.mkOption {
            default = "127.0.0.1";
            type = lib.types.str;
            description = "Address for Nightscout to bind to.";
          };

          port = registry.option lib.types.port;

          openFirewall = lib.mkOption {
            default = false;
            type = lib.types.bool;
            description = "Whether to open the listen port in the firewall.";
          };

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          customTitle = lib.mkOption {
            type = lib.types.str;
            default = "Masood Ahmed";
            description = "Custom title displayed in the Nightscout web UI.";
          };
        };
      };
    };
  };

  # Set even where the service is off: the options have no default.
  config = {
    homelab = {
      services = {
        nightscout = {
          port = registry.entry.ports.http.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
