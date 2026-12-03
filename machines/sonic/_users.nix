# Admin user for remote management — sudo (wheel) + SSH access, no desktop.
# masoodahmed's home is not persisted (tmpfs root wipes it on reboot);
# this account exists solely for SSH-in administration.
{config, ...}: let
  table = import ../../lib/registry.nix;
in {
  config = {
    users = {
      users = {
        masoodahmed = {
          isNormalUser = true;
          # Identity masoodahmed's uid from lib/registry.nix — "Admin on every
          # machine", so this number matches every other host. Changing a human
          # UID needs the chown runbook in machines/ixian/install.org.
          uid = table.identities.masoodahmed.uid.number;
          description = "masoodahmed";

          extraGroups = [
            "wheel"
          ];

          openssh = {
            authorizedKeys = {
              keys = [
                "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAfTOXZ6W+DhUQcytGQ1ob+eFPQwbyiTB8wXnRSiYqpK"
                "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBv3kEMJd555u7Rb8ofRfC3K2k5v9qjnz9tsbxli9tp8 me@ahmedmasood.com"
              ];
            };
          };

          hashedPasswordFile = config.sops.secrets."user/masoodahmed-password".path;
        };
      };
    };
  };
}
