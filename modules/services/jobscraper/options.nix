# Options — Job Scraper (domain, port, OAuth).
{
  config,
  lib,
  ...
}: let
  # Ports and service ids are allocated by the fleet table. (docs/adr/0001)
  slot = config.homelab.registry.services.jobscraper;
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

          listenPort = lib.mkOption {
            default = slot.listen.port;
            type = lib.types.port;
            description = "Port Job Scraper listens on for HTTP requests.";
          };
        };
      };
    };
  };
}
