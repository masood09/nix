# Options — SSH server (listen port, authorized keys).
{
  config,
  lib,
  ...
}: let
  homelabCfg = config.homelab;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "ssh";
in {
  options = {
    homelab = {
      services = {
        ssh = {
          listenPort = registry.option lib.types.port;

          # Optional: restrict who can even attempt login
          allowUsers = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [homelabCfg.primaryUser.userName];
            description = "If non-empty, only these users may SSH in (AllowUsers).";
          };
        };
      };
    };
  };

  # Set from the table rather than as a default: this module has no enable
  # gate, but the number is still the Registry's alone.
  config = {
    homelab = {
      services = {
        ssh = {
          listenPort = registry.entry.ports.ssh.number;
        };
      };
    };
  };
}
