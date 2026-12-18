# Options — n8n workflow automation (domain, port, ZFS).
{
  config,
  lib,
  ...
}: let
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "n8n";
in {
  options = {
    homelab = {
      services = {
        n8n = {
          enable = lib.mkEnableOption "n8n workflow automation.";

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "n8n.${config.networking.domain}";
            description = "Domain name for the n8n web interface.";
          };

          # Upstream's N8N_USER_FOLDER is read-only at /var/lib/n8n, so this is
          # where the dataset mounts, not a choice.
          dataDir = lib.mkOption {
            type = lib.types.str;
            default = "/var/lib/n8n";
            readOnly = true;
            description = "n8n's user folder: the SQLite database, binary data and the workflows' scratch files.";
          };

          listenPort = registry.option lib.types.port;

          taskBrokerPort = registry.option lib.types.port;

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          zfs = zfsOpts {
            serviceName = "n8n";
            dataset = "dpool/tank/services/n8n";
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

  # Set even where n8n is off: the options have no default.
  config = {
    homelab = {
      services = {
        n8n = {
          listenPort = registry.entry.ports.http.number;
          taskBrokerPort = registry.entry.ports.taskBroker.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
