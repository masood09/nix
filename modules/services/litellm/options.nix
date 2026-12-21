# Options — LiteLLM gateway (container image, catalog, routing, Authentik SSO).
{
  config,
  lib,
  ...
}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "litellm";

  backendType = lib.types.submodule {
    options = {
      apiBase = lib.mkOption {
        type = lib.types.str;
        example = "http://ixian.dns.headscale.example.com:8922/v1";
        description = "OpenAI-compatible base URL of the engine.";
      };

      models = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        example = {
          local-qwen = "qwen3.8-flash-next-iq3_xxs";
        };
        description = "Models this engine serves: the name clients use, to the name the engine knows.";
      };

      apiKeyEnv = lib.mkOption {
        type = lib.types.str;
        default = "BACKEND_KEY";
        description = "Variable of environmentFile holding the key sent to this engine.";
      };

      contextLength = lib.mkOption {
        type = lib.types.ints.positive;
        description = "Context window of the engine's models in tokens (what it is started with).";
      };

      clientContextLimit = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.positive;
        default = null;
        example = 131072;
        description = ''
          Context programs.pi tells Pi the models have, where that should be
          less than contextLength: Pi compacts sessions against it, so a slow
          engine's prefills stay short. The engine and the gateway's catalog
          keep contextLength. Null tells Pi contextLength.
        '';
      };

      maxOutputTokens = lib.mkOption {
        type = lib.types.ints.positive;
        description = "Largest completion a client should request from these models.";
      };

      # What the engine behind these models accepts and produces. Clients
      # read them off the catalog instead of guessing: programs.pi writes
      # them into Pi's `input` and `reasoning` fields, and Pi only offers image
      # attachments to models whose input includes image. Values match how the
      # engines are started: Strata runs Qwen3.8's picture reader
      # (strata.vision = "cpu") and llama.cpp serves Gemma with its mmproj
      # projector.
      supportsVision = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether requests may include images, i.e. the engine runs a picture projector.";
      };

      # Whether the engine behind these models produces thinking, i.e.
      # whether clients should offer thinking controls at all. Only a model
      # that answers with `reasoning_content` belongs here: Pi shows a
      # thinking level for `reasoning` models. Strata does produce it (checked
      # 2026-11-28 through this gateway on qwen3.8), while heartbeat's
      # llama.cpp router passes `--chat-template-kwargs
      # {"enable_thinking":false}` to every model section
      # (modules/services/llama-cpp), so Gemma answers directly.
      supportsReasoning = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether the engine's models produce thinking (reasoning_content).";
      };

      supportsReasoningBudget = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether the engine reads reasoning_budget_tokens, which Strata does and hosted APIs do not.";
      };

      # Local inference has no API price, so this carries the list price of the
      # public API serving the same model; the spend dashboard then shows what
      # a request would have cost in the cloud. Values are USD per token, and
      # LiteLLM warns (missing_pricing_key) and logs $0 spend for deployments
      # that have none. Caveat checked on v1.108.9: a rate that YAML renders
      # dotless (2e-08) loads as a string in PyYAML, but the router parses
      # model_info with pydantic float fields and coerces it back; the current
      # pkgs.formats.yaml happens to keep the dot (2.0e-08) anyway.
      pricing = lib.mkOption {
        type = lib.types.nullOr (lib.types.submodule {
          options = {
            inputCostPerToken = lib.mkOption {
              type = lib.types.numbers.nonnegative;
              description = "Written to model_info.input_cost_per_token.";
            };
            outputCostPerToken = lib.mkOption {
              type = lib.types.numbers.nonnegative;
              description = "Written to model_info.output_cost_per_token.";
            };
          };
        });
        default = null;
        description = "Reference pricing for virtual-key spend tracking, or null to leave the backend unpriced.";
      };
    };
  };
in {
  options = {
    homelab = {
      services = {
        litellm = {
          enable = lib.mkEnableOption "LiteLLM, the authenticated OpenAI-compatible gateway in front of the local engines";

          image = lib.mkOption {
            type = lib.types.str;
            # renovate: datasource=docker depName=ghcr.io/berriai/litellm-non_root
            default = "ghcr.io/berriai/litellm-non_root:v1.108.9@sha256:49164609b06c4c579ea2f277177061a3339c10f26268ec7baf27ce104c1bce13";
            description = ''
              Container image, pinned by tag and digest. Upstream signs every
              image with cosign; before changing the pin, verify the new digest
              against the key from upstream commit e82a3c6 (the key was rotated
              on 2026-10-23 after the October GHCR incident):
              `cosign verify --key https://raw.githubusercontent.com/BerriAI/litellm/e82a3c646908ba0a6ee0beddc4310d7a6cac4065/cosign.pub <image>@<digest>`.
            '';
          };

          webDomain = lib.mkOption {
            type = lib.types.str;
            default = "llm.${config.networking.domain}";
            defaultText = lib.literalExpression ''"llm.''${config.networking.domain}"'';
            description = "Hostname Caddy serves LiteLLM on (API under /v1, admin UI under /ui).";
          };

          # Loopback only, behind Caddy.
          listenPort = registry.option lib.types.port;

          environmentFile = lib.mkOption {
            type = lib.types.str;
            example = lib.literalExpression ''config.sops.templates."litellm.env".path'';
            description = ''
              Env file with the secrets: LITELLM_MASTER_KEY, LITELLM_SALT_KEY
              (never change it once set: it encrypts credentials stored in the
              DB), DATABASE_URL, every backend's apiKeyEnv, and
              GENERIC_CLIENT_SECRET when Authentik is enabled.
            '';
          };

          backends = lib.mkOption {
            type = lib.types.attrsOf backendType;
            default = {};
            description = "Engines LiteLLM routes to, keyed by a short name.";
          };

          # Separate from backends: an image model has no context or output
          # limits, and programs.pi's chat catalog must not list it.
          imageModels = lib.mkOption {
            type = lib.types.attrsOf (lib.types.submodule {
              options = {
                model = lib.mkOption {
                  type = lib.types.str;
                  example = "dashscope/qwen-image-3.0-pro";
                  description = "LiteLLM's name for the model, with its provider prefix.";
                };

                apiBase = lib.mkOption {
                  type = lib.types.str;
                  description = "Full URL image requests are posted to.";
                };

                apiKeyEnv = lib.mkOption {
                  type = lib.types.str;
                  description = "Variable of environmentFile holding the key.";
                };

                costPerImage = lib.mkOption {
                  type = lib.types.numbers.nonnegative;
                  description = "Written to model_info.output_cost_per_image, for spend tracking.";
                };
              };
            });
            default = {};
            description = "Image generation models, keyed by the name clients use.";
          };

          fallbacks = lib.mkOption {
            type = lib.types.attrsOf (lib.types.listOf lib.types.str);
            default = {};
            example = {
              local-qwen = ["local-gemma"];
            };
            description = ''
              Models to try, in order, when a model fails (any error, such as
              ixian's 503 while it is gaming). A key needs access to the
              fallback model too, or the fallback is refused.
            '';
          };

          mcpServers = lib.mkOption {
            type = lib.types.attrsOf (lib.types.submodule {
              options = {
                url = lib.mkOption {
                  type = lib.types.str;
                  example = "http://127.0.0.1:8927/mcp";
                  description = "Streamable HTTP endpoint of the MCP server.";
                };

                description = lib.mkOption {
                  type = lib.types.str;
                  default = "";
                  description = "What the server is for, shown to clients and in the UI.";
                };

                bearerTokenEnv = lib.mkOption {
                  type = lib.types.nullOr lib.types.str;
                  default = null;
                  example = "GITHUB_MCP_TOKEN";
                  description = ''
                    Environment variable of the LiteLLM container (set through
                    environmentFile) holding the token LiteLLM sends to the
                    server as "Authorization: Bearer". For remote servers that
                    authenticate each request; the token stays out of the
                    store. Null sends none.
                  '';
                };

                headers = lib.mkOption {
                  type = lib.types.attrsOf lib.types.str;
                  default = {};
                  example = {
                    X-MCP-Readonly = "true";
                  };
                  description = "Fixed, non-secret headers LiteLLM sends with every request to the server.";
                };
              };
            });
            default = {};
            description = ''
              MCP servers LiteLLM offers to clients at https://<webDomain>/mcp,
              keyed by name. A server is closed to every key until the key (or
              its team) is granted it in the UI or API, so adding one gives no
              existing key access. Split them into connectable groups with
              homelab.mcp.bundles (machines/mentat/_mcp.nix): each group is
              served at https://<webDomain>/mcp/<servers> as well.
            '';
          };

          requestTimeout = lib.mkOption {
            type = lib.types.ints.positive;
            default = 1800;
            description = ''
              Seconds a request (streaming included) may take. Covers a size
              switch on ixian, which can queue for up to model-router's maxWait.
            '';
          };

          authentik = {
            enable = lib.mkEnableOption "admin UI login through Authentik (generic OIDC)";

            url = lib.mkOption {
              type = lib.types.str;
              default = "https://auth.${config.networking.domain}";
              defaultText = lib.literalExpression ''"https://auth.''${config.networking.domain}"'';
              description = "Base URL of Authentik.";
            };

            clientId = lib.mkOption {
              type = lib.types.str;
              default = "litellm";
              description = "Client ID of the Authentik OAuth2 provider (its redirect URI is https://<webDomain>/sso/callback).";
            };

            adminGroup = lib.mkOption {
              type = lib.types.str;
              default = "litellm-admins";
              description = ''
                Authentik group whose members get LiteLLM's proxy_admin role,
                read from the token's groups claim. Everyone else who can log
                in gets internal_user_viewer.
              '';
            };
          };
        };
      };
    };
  };

  # Set even where the service is off: the option has no default.
  config = {
    homelab = {
      services = {
        litellm = {
          listenPort = registry.entry.ports.http.number;
        };
      };
    };
  };
}
