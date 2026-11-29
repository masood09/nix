# Options — IT-Tools utility dashboard (domain, port).
{
  config,
  lib,
  ...
}: let
  # Ports and service ids are allocated by the fleet table. (docs/adr/0001)
  slot = config.homelab.registry.services.ittools;
in {
  options = {
    homelab = {
      services = {
        ittools = {
          enable = lib.mkEnableOption "Whether to enable IT-Tools.";

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "ittools.${config.networking.domain}";
            description = "Domain name for the IT-Tools web interface.";
          };

          listenAddress = lib.mkOption {
            default = "127.0.0.1";
            type = lib.types.str;
            description = "Address for IT-Tools to bind to.";
          };

          listenPort = lib.mkOption {
            default = slot.listen.port;
            type = lib.types.port;
            description = "Port for the IT-Tools web server.";
          };
        };
      };
    };
  };
}
