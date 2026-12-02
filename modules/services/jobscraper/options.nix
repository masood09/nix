# Options — Job Scraper (domain, port, OAuth).
{
  config,
  lib,
  ...
}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "jobscraper";
in {
  options = {
    homelab = {
      services = {
        jobscraper = {
          enable = lib.mkEnableOption "Whether to enable Job Scraper.";

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "jobscraper.${config.networking.domain}";
            description = "Domain name for the Job Scraper web interface.";
          };

          listenAddress = lib.mkOption {
            default = "127.0.0.1";
            type = lib.types.str;
            description = "Address Job Scraper listens on for HTTP requests.";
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
        jobscraper = {
          listenPort = registry.entry.ports.http.number;
        };
      };
    };
  };
}
