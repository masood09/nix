# Options — SSH server (listen port, authorized keys).
{
  config,
  lib,
  ...
}: let
  # Ports and service ids are allocated by the fleet table. (docs/adr/0001)
  slot = config.homelab.registry.services.ssh;
  homelabCfg = config.homelab;
in {
  options = {
    homelab = {
      services = {
        ssh = {
          listenPort = lib.mkOption {
            default = slot.listen.port;
            type = lib.types.port;
            description = "The port of the SSH server.";
          };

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
}
