# Options — Open WebUI chat front end (domain, port, LiteLLM backend, OIDC, ZFS).
{
  config,
  lib,
  ...
}: let
  zfsOpts = (import ../../../lib/zfs-options.nix {inherit lib;}).mkZfsOptions;
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "open-webui";
in {
  options = {
    homelab = {
      services = {
        open-webui = {
          enable = lib.mkEnableOption "Open WebUI, the chat front end for the LiteLLM gateway";

          webDomain = lib.mkOption {
            type = lib.types.str;
            # Not chat.<domain>: that is Matrix's rootDomain (Synapse client
            # API and .well-known discovery), so reusing it would collide on
            # the Caddy vhost and break federation.
            default = "llmchat.${config.networking.domain}";
            defaultText = lib.literalExpression ''"llmchat.''${config.networking.domain}"'';
            description = "Public hostname for Open WebUI.";
          };

          dataDir = lib.mkOption {
            type = lib.types.str;
            default = "/var/lib/open-webui";
            description = "State directory (SQLite DB, uploads, vector DB, embedding model cache).";
          };

          listenAddress = lib.mkOption {
            type = lib.types.str;
            default = "127.0.0.1";
            description = "Address on which Open WebUI listens behind Caddy.";
          };

          listenPort = registry.option lib.types.port;

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          inference = {
            baseUrl = lib.mkOption {
              type = lib.types.str;
              default = "https://llm.${config.networking.domain}/v1";
              defaultText = lib.literalExpression ''"https://llm.''${config.networking.domain}/v1"'';
              description = ''
                OpenAI-compatible endpoint: the LiteLLM gateway on mentat.
                OPENAI_API_KEY in the sops .env is Open WebUI's own LiteLLM
                virtual key.
              '';
            };

            imageModel = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              example = "cloud-qwen-image";
              description = ''
                Gateway model that makes images in chats, through baseUrl with
                the same key, which must be allowed it. Every user may use it.
                Null leaves image generation off.
              '';
            };

            mcpUrl = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = "https://llm.${config.networking.domain}/mcp";
              defaultText = lib.literalExpression ''"https://llm.''${config.networking.domain}/mcp"'';
              description = ''
                LiteLLM's MCP gateway, which every entry of mcpConnections
                connects to. They authenticate with the same OPENAI_API_KEY,
                whose LiteLLM grants cap the servers. Null leaves them out.
              '';
            };

            mcpConnections = lib.mkOption {
              type = lib.types.attrsOf (lib.types.submodule {
                options = {
                  name = lib.mkOption {
                    type = lib.types.str;
                    description = "Name shown in Open WebUI's tool list.";
                  };

                  description = lib.mkOption {
                    type = lib.types.str;
                    default = "";
                    description = "What the connection is for.";
                  };

                  servers = lib.mkOption {
                    type = lib.types.nonEmptyListOf lib.types.str;
                    example = ["searxng" "github"];
                    description = ''
                      LiteLLM MCP server names the connection carries, sent as
                      x-mcp-servers. The key must be granted each of them in
                      LiteLLM.
                    '';
                  };

                  groups = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = [];
                    description = ''
                      Open WebUI group IDs that may use the connection (Admin
                      panel → Users → Groups; groups come from Authentik).
                      Empty means admins only; admins see every connection.
                    '';
                  };
                };
              });
              default = {};
              description = ''
                Tool connections to LiteLLM's MCP gateway, keyed by an ID, each
                carrying only some servers. Smaller tool lists fit smaller
                models and keep a chat to the tools it needs.
              '';
            };
          };

          oidc = {
            providerUrl = lib.mkOption {
              type = lib.types.str;
              default = "https://auth.${config.networking.domain}/application/o/openwebui/.well-known/openid-configuration";
              defaultText = lib.literalExpression ''"https://auth.''${config.networking.domain}/application/o/openwebui/.well-known/openid-configuration"'';
              description = ''
                Authentik OpenID discovery URL. The provider's redirect URI is
                https://<webDomain>/oauth/oidc/callback; OAUTH_CLIENT_SECRET
                lives in the sops .env.
              '';
            };

            clientId = lib.mkOption {
              type = lib.types.str;
              default = "openwebui";
              description = "OpenID client ID for Open WebUI.";
            };
          };

          zfs = zfsOpts {
            serviceName = "Open WebUI";
            dataset = "dpool/tank/services/open-webui";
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

  # Set even where the service is off: the options have no default.
  config = {
    homelab = {
      services = {
        open-webui = {
          listenPort = registry.entry.ports.http.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
