# Sops secret declarations — paths, owners, and restart triggers for this machine.
{config, ...}: {
  config = {
    sops = {
      secrets = {
        "alloy/.env" = {
          restartUnits = ["alloy.service"];
        };

        # Signs Attic's upload tokens. Changing it cancels all of them.
        "attic/token-key" = {
          sopsFile = ./secrets.sops.yaml;
        };

        # Shared Cloudflare DNS token for the wildcard ACME certificate.
        "cloudflare/api-key" = {
          restartUnits = ["acme-setup.service"];
        };

        "tailscale/preauth-key" = {
          sopsFile = ./secrets.sops.yaml;
        };

        # Encryption keys of the data pools' container datasets
        # (keylocation file:///run/secrets/<pool>_key, disko/default.nix).
        "cipool_key" = {
          sopsFile = ./secrets.sops.yaml;
        };

        "agentpool_key" = {
          sopsFile = ./secrets.sops.yaml;
        };

        # ZFS event notifications (modules/nixos/zfs/notification.nix).
        "zed/discord-zfs-webhook" = {};
      };

      templates = {
        # Read by systemd (root) as Attic's EnvironmentFile.
        "attic.env" = {
          content = ''
            ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64=${config.sops.placeholder."attic/token-key"}
          '';
          restartUnits = ["atticd.service"];
        };
      };
    };
  };
}
