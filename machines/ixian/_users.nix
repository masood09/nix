# Console gaming account, plus the homelab.desktop.gaming.user binding that names it.
{config, ...}: let
  gamingUser = config.homelab.desktop.gaming.user;
  table = import ../../lib/registry.nix;
in {
  config = {
    # Deliberately not homelab.primaryUser: on ixian the primary user is the
    # admin (masoodahmed), who keeps wheel and SSH access, while this account
    # is the unprivileged one that autologins into Steam Gaming Mode.
    homelab = {
      desktop = {
        gaming = {
          user = "voyageonwheels";
        };
      };
    };

    users = {
      users = {
        ${gamingUser} = {
          isNormalUser = true;
          # Identity keys are usernames for a human, so this console account's
          # uid comes from identity voyageonwheels' entry in lib/registry.nix.
          # Human UIDs are unique fleet-wide — 1001 is zainahmed on sonic — and a
          # console account missing from the table is a new identity to add there.
          # NixOS rewrites /etc/passwd but never re-owns the already-persisted
          # home, so a change here needs the chown runbook in
          # machines/ixian/install.org.
          uid = table.identities.${gamingUser}.uid.number;
          description = gamingUser;

          extraGroups = [
            "audio"
            "input"
            # Lets Steam's network settings manage connections through
            # NetworkManager without a polkit prompt.
            "networkmanager"
            "video"
          ];
        };
      };
    };
  };
}
