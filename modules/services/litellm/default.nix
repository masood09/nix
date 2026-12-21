# LiteLLM — the authenticated OpenAI-compatible gateway in front of the local
# engines (model-router/Strata on ixian, llama.cpp on heartbeat) and a
# hosted API (QwenCloud):
#
#   client ──https──> Caddy (webDomain) ──> LiteLLM (127.0.0.1:listenPort)
#                                             ├─> engine A over the tailnet
#                                             └─> engine B over the tailnet
#
# It runs the upstream non-root image under Podman rather than the nixpkgs
# module: per-client virtual keys, spend tracking and UI login need LiteLLM's
# database, and nixpkgs' Prisma has no query engine wired, so it would
# download one on first start. The image ships Prisma's engines and runs it
# offline (PRISMA_OFFLINE_MODE). It runs as the image's own user (65534).
#
# Host networking, so the container resolves the engines' MagicDNS names and
# the database host the same way the host does, and LiteLLM is bound to
# loopback with --host (nothing opens listenPort in the firewall).
#
# Routing: each backend names its models for clients and maps them to the
# engine's names, and fallbacks name what to try when a model fails.
# num_retries is 0 on purpose: a retry would re-enter model-router's
# switch queue from the start, while a fallback goes to another engine.
#
# Keys: the master key is for bootstrap and admin only. Clients get virtual
# keys, created in the UI or API, each limited to its models (a fallback
# model must be allowed too).
{
  config,
  lib,
  pkgs,
  ...
}: let
  homelabCfg = config.homelab;
  cfg = homelabCfg.services.litellm;
  caddyEnabled = config.services.caddy.enable;

  yaml = pkgs.formats.yaml {};

  deployment = name: backend: model: {
    model_name = name;
    litellm_params = {
      model = "openai/${model}";
      api_base = backend.apiBase;
      api_key = "os.environ/${backend.apiKeyEnv}";
    };
    model_info =
      {
        max_input_tokens = backend.contextLength;
        max_output_tokens = backend.maxOutputTokens;
      }
      // lib.optionalAttrs (backend.pricing != null) {
        input_cost_per_token = backend.pricing.inputCostPerToken;
        output_cost_per_token = backend.pricing.outputCostPerToken;
      };
  };

  imageDeployment = name: m: {
    model_name = name;
    litellm_params = {
      inherit (m) model;
      api_base = m.apiBase;
      api_key = "os.environ/${m.apiKeyEnv}";
      # Open WebUI always sends response_format, which the DashScope adapter
      # refuses unless told to drop it.
      drop_params = true;
    };
    model_info = {
      mode = "image_generation";
      output_cost_per_image = m.costPerImage;
    };
  };

  servedNames = lib.concatMap (b: lib.attrNames b.models) (lib.attrValues cfg.backends) ++ lib.attrNames cfg.imageModels;

  modelList =
    lib.concatMap (b: lib.mapAttrsToList (name: model: deployment name b model) b.models) (lib.attrValues cfg.backends)
    ++ lib.mapAttrsToList imageDeployment cfg.imageModels;

  # allow_all_keys and available_on_public_internet are LiteLLM's defaults
  # spelled out: no key reaches a server unless granted it, and the key is the
  # gate rather than the client's address.
  mcpServers = lib.mapAttrs (_: s:
    {
      inherit (s) url description;
      transport = "http";
      allow_all_keys = false;
      available_on_public_internet = true;
    }
    // lib.optionalAttrs (s.bearerTokenEnv != null) {
      # LiteLLM resolves os.environ/ references across its config.
      auth_type = "bearer_token";
      authentication_token = "os.environ/${s.bearerTokenEnv}";
    }
    // lib.optionalAttrs (s.headers != {}) {
      static_headers = s.headers;
    })
  cfg.mcpServers;

  configFile = yaml.generate "litellm-config.yaml" ({
      model_list = modelList;

      general_settings =
        {
          master_key = "os.environ/LITELLM_MASTER_KEY";
          database_url = "os.environ/DATABASE_URL";
          # Caddy on loopback is the only proxy: its X-Forwarded-For then
          # attributes failed UI sign-ins to the real client, which turns on
          # the per-address limit. No header-based auth mode is enabled, so it
          # trusts nothing else.
          trusted_proxy_ranges = [
            "127.0.0.1/32"
          ];
          # Open WebUI sends one virtual key for all its users and names the
          # person in this header; mapping it to the customer role records them
          # as the request's end user, for per-person spend and budgets.
          # Attribution only: the key still gates access, and clients without
          # the header (Karakeep, agents) are unaffected.
          user_header_mappings = [
            {
              header_name = "X-OpenWebUI-User-Email";
              litellm_user_role = "customer";
            }
          ];
        }
        // lib.optionalAttrs cfg.authentik.enable {
          # The master key stays an API credential only: with SSO, it no longer
          # signs in to the UI as proxy admin, so UI access always goes through
          # Authentik (and its MFA).
          disable_env_credential_login = true;
        };

      litellm_settings = {
        request_timeout = cfg.requestTimeout;
      };

      router_settings = {
        num_retries = 0;
        fallbacks = lib.mapAttrsToList (model: to: {${model} = to;}) cfg.fallbacks;
        # A held ixian answers at once, so one failure is enough to stop
        # sending to it for a while, and the fallback serves meanwhile.
        allowed_fails = 1;
        cooldown_time = 30;
      };
    }
    // lib.optionalAttrs (cfg.mcpServers != {}) {
      mcp_servers = mcpServers;
    });

  authentikEnv = lib.optionalAttrs cfg.authentik.enable {
    PROXY_BASE_URL = "https://${cfg.webDomain}";
    GENERIC_CLIENT_ID = cfg.authentik.clientId;
    GENERIC_AUTHORIZATION_ENDPOINT = "${cfg.authentik.url}/application/o/authorize/";
    GENERIC_TOKEN_ENDPOINT = "${cfg.authentik.url}/application/o/token/";
    GENERIC_USERINFO_ENDPOINT = "${cfg.authentik.url}/application/o/userinfo/";
    GENERIC_SCOPE = "openid email profile";
    GENERIC_CLIENT_USE_PKCE = "true";
    # Python dict literal (upstream parses it with ast.literal_eval).
    GENERIC_ROLE_MAPPINGS_ROLES = ''{"proxy_admin": ["${cfg.authentik.adminGroup}"]}'';
    GENERIC_ROLE_MAPPINGS_GROUP_CLAIM = "groups";
    GENERIC_ROLE_MAPPINGS_DEFAULT_ROLE = "internal_user_viewer";
  };
in {
  imports = [
    ./options.nix
  ];

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = homelabCfg.services.podman.enable;
        message = "LiteLLM runs as a Podman container: enable homelab.services.podman.";
      }
      {
        # LiteLLM prefixes each tool with its server's name and "-", and
        # refuses to start (taking every model down with it) on a name that
        # contains one.
        assertion = lib.all (n: !lib.hasInfix "-" n) (lib.attrNames cfg.mcpServers);
        message = "homelab.services.litellm.mcpServers names may not contain '-' (LiteLLM's tool-prefix separator); use '_'.";
      }
      {
        assertion = lib.allUnique servedNames;
        message = "homelab.services.litellm.backends and imageModels name the same model twice.";
      }
      {
        assertion = lib.all (n: lib.elem n servedNames) (lib.attrNames cfg.fallbacks ++ lib.concatLists (lib.attrValues cfg.fallbacks));
        message = "homelab.services.litellm.fallbacks may only name served models.";
      }
    ];

    virtualisation = {
      oci-containers = {
        containers = {
          litellm = {
            inherit (cfg) image;
            autoStart = true;

            volumes = [
              "${configFile}:/app/config.yaml:ro"
            ];

            environment =
              {
                LITELLM_LOG = "INFO";
              }
              // authentikEnv;

            environmentFiles = [
              cfg.environmentFile
            ];

            cmd = [
              "--config"
              "/app/config.yaml"
              "--host"
              "127.0.0.1"
              "--port"
              (toString cfg.listenPort)
            ];

            extraOptions = [
              "--network=host"
            ];
          };
        };
      };
    };

    services = {
      caddy = lib.mkIf caddyEnabled {
        virtualHosts = {
          "${cfg.webDomain}" = {
            useACMEHost = config.networking.domain;
            extraConfig = ''
              reverse_proxy http://127.0.0.1:${toString cfg.listenPort} {
                # Stream tokens as they come (SSE).
                flush_interval -1
              }
            '';
          };
        };
      };
    };
  };
}
