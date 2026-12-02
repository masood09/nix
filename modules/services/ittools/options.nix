# Options — IT-Tools utility dashboard (domain, port).
{
  config,
  lib,
  ...
}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "ittools";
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

          listenPort = registry.option lib.types.port;
        };
      };
    };
  };

  # Set even where the service is off: the options have no default.
  config = {
    homelab = {
      services = {
        ittools = {
          listenPort = registry.entry.ports.http.number;
        };
      };
    };
  };
}
