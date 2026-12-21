# Sops secret declarations — paths, owners, and restart triggers for this machine.
{config, ...}: let
  ph = config.sops.placeholder;
  table = import ../../lib/registry.nix;
in {
  config = {
    sops = {
      secrets = {
        # ixian's MAC address (aa:bb:cc:dd:ee:ff), the target of the
        # Wake-on-LAN magic packet wake-ixian sends (_wol.nix). Kept out of
        # this public repo; root-only, read through LoadCredential.
        "wol/ixian-mac" = {
          sopsFile = ./secrets.sops.yaml;
        };

        # Token of Grafana's read-only (Viewer) service account, for the
        # Grafana MCP server behind LiteLLM (_mcp.nix). Root-only, read
        # through LoadCredential.
        "grafana/mcp-token" = {
          sopsFile = ./secrets.sops.yaml;
          restartUnits = ["mcp-grafana.service"];
        };

        "alloy/.env" = {
          restartUnits = ["alloy.service"];
        };

        # Shared Cloudflare DNS token for the wildcard ACME certificate Caddy
        # serves llm.mantannest.com with.
        "cloudflare/api-key" = {
          restartUnits = ["acme-setup.service"];
        };

        # LiteLLM. The shared ones (secrets/secrets.sops.yaml) are also used
        # on heartbeat (llama.cpp, Postgres) and ixian (model-router); the
        # rest are mentat's own. They only reach LiteLLM through the env file
        # below, so they stay root-only.
        "llm/backend-key" = {};
        "litellm/db-password" = {};
        # QwenCloud Token Plan key (sk-sp-...), for the cloud-* models.
        "litellm/qwencloud-key" = {
          sopsFile = ./secrets.sops.yaml;
        };
        "litellm/master-key" = {
          sopsFile = ./secrets.sops.yaml;
        };
        # Encrypts the credentials LiteLLM stores in its database. Never
        # change it once set, or those become unreadable.
        "litellm/salt-key" = {
          sopsFile = ./secrets.sops.yaml;
        };
        # Client secret of the Authentik OAuth2 provider (client id litellm).
        "litellm/authentik-client-secret" = {
          sopsFile = ./secrets.sops.yaml;
        };

        # Long-lived access token of the Home Assistant user ha-mcp acts as
        # (_mcp.nix). Admin, since the homeassistant_admin server writes;
        # the homeassistant server is read-only by ha-mcp's /readonly mode.
        # Reaches the service only through the env file below.
        "homeassistant/mcp-token" = {
          sopsFile = ./secrets.sops.yaml;
        };

        # Fine-grained GitHub token with read-only permissions, which LiteLLM
        # sends to GitHub's hosted MCP server (the github server, _mcp.nix).
        "github/mcp-token" = {
          sopsFile = ./secrets.sops.yaml;
        };

        "tailscale/preauth-key" = {
          sopsFile = ./secrets.sops.yaml;
        };

        "zed/discord-zfs-webhook" = {};
      };

      templates = {
        # Read by Podman (root) as the container's --env-file.
        "litellm.env" = {
          content = ''
            LITELLM_MASTER_KEY=${ph."litellm/master-key"}
            LITELLM_SALT_KEY=${ph."litellm/salt-key"}
            DATABASE_URL=postgresql://litellm:${ph."litellm/db-password"}@heartbeat.dns.headscale.mantannest.com:${toString table.identities.postgresql.ports.postgresql.number}/litellm
            BACKEND_KEY=${ph."llm/backend-key"}
            QWENCLOUD_TOKEN_PLAN_KEY=${ph."litellm/qwencloud-key"}
            GENERIC_CLIENT_SECRET=${ph."litellm/authentik-client-secret"}
            GITHUB_MCP_TOKEN=${ph."github/mcp-token"}
          '';
          restartUnits = ["podman-litellm.service"];
        };

        # Read by systemd (root) as ha-mcp's EnvironmentFile; ha-mcp takes
        # the token only from the environment.
        "ha-mcp.env" = {
          content = ''
            HOMEASSISTANT_TOKEN=${ph."homeassistant/mcp-token"}
          '';
          restartUnits = ["mcp-homeassistant.service"];
        };
      };
    };
  };
}
