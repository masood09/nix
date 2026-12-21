# Open WebUI — chat front end for the local LLM stack. Wraps the upstream
# nixpkgs `services.open-webui` module with a static user, an optional ZFS
# dataset, and a Caddy vhost. Authentik OIDC is the only login method, and
# every model request goes through the LiteLLM gateway on mentat.
#
# Secrets (sops `open-webui/.env`, loaded as EnvironmentFile, which systemd
# applies over Environment=): WEBUI_SECRET_KEY, OPENAI_API_KEY (LiteLLM
# virtual key), OAUTH_CLIENT_SECRET.
#
# License: nixpkgs marks open-webui non-free (license.free = false, after
# upstream's relicensing), the first non-free nixpkgs package in a service
# closure. The host's allowUnfree doesn't reach the unstable package set, so
# openWebuiPackage below allows it explicitly.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  homelabCfg = config.homelab;
  cfg = homelabCfg.services.open-webui;
  caddyEnabled = config.services.caddy.enable;

  # 0.13.x carries the OAuth and config-handling behavior this module is
  # written against (verified on 0.13.3). The override was pinned when the
  # stable input shipped 0.12.5; 26.11 stable ships 0.13.3 against unstable's
  # 0.13.4, so stable is worth a test. Unlike actual/immich/karakeep this
  # can't use
  # `inputs.nixpkgs-unstable.legacyPackages`: that instance is built without
  # our nixpkgs.config, so its unfree check rejects open-webui. Import it
  # instead, allowing only this one package.
  openWebuiPackage =
    (import inputs.nixpkgs-unstable {
      inherit (pkgs.stdenv.hostPlatform) system;
      config = {
        allowUnfreePredicate = pkg: lib.getName pkg == "open-webui";
      };
    }).open-webui;

  # One tool connection per mcpConnections entry, all to LiteLLM's /mcp,
  # each narrowed to its servers by x-mcp-servers. Group grants open a
  # connection to those Open WebUI groups; with none, Open WebUI keeps it
  # admin-only. Non-secret parts come from Nix as JSON, the key from the
  # environment.
  mcpSpec = builtins.toJSON (lib.mapAttrsToList (id: c: {
      inherit id;
      inherit (c) name description servers groups;
    })
    cfg.inference.mcpConnections);

  hasMcp = cfg.inference.mcpUrl != null && cfg.inference.mcpConnections != {};
  hasImages = cfg.inference.imageModel != null;

  # Settings that need the gateway key, which only the sops .env holds.
  openWebuiWithKey = pkgs.writeShellApplication {
    name = "open-webui-with-key";
    runtimeInputs = [pkgs.jq];
    text = ''
      : "''${OPENAI_API_KEY:?OPENAI_API_KEY must be set in the sops .env}"
      ${lib.optionalString hasImages ''
        export IMAGES_OPENAI_API_KEY="$OPENAI_API_KEY"
      ''}
      ${lib.optionalString hasMcp ''
        TOOL_SERVER_CONNECTIONS="$(jq -cn \
          --arg url ${lib.escapeShellArg cfg.inference.mcpUrl} \
          --arg key "$OPENAI_API_KEY" \
          --argjson spec ${lib.escapeShellArg mcpSpec} \
          '[$spec[] | {
            type: "mcp",
            url: $url,
            path: "",
            auth_type: "bearer",
            key: $key,
            headers: {"x-mcp-servers": (.servers | join(","))},
            config: {
              enable: true,
              access_grants: [.groups[] | {principal_type: "group", principal_id: ., permission: "read"}]
            },
            info: {id: .id, name: .name, description: .description}
          }]')"
        export TOOL_SERVER_CONNECTIONS
      ''}
      exec ${openWebuiPackage}/bin/open-webui "$@"
    '';
  };
  persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};
  systemdHelpers = import ../../../lib/systemd-helpers.nix {inherit lib pkgs;};
  permSvc = systemdHelpers.mkPermissionService {
    name = "open-webui";
    inherit (cfg) dataDir;
    user = "open-webui";
    group = "open-webui";
    mainServices = ["open-webui"];
    zfs = {
      inherit (cfg.zfs) enable;
      datasetServiceName = "zfs-dataset-open-webui";
    };
  };
in {
  imports = [
    ./options.nix
  ];

  config = lib.mkIf cfg.enable {
    homelab = {
      zfs = {
        datasets = {
          open-webui = lib.mkIf cfg.zfs.enable {
            inherit (cfg.zfs) dataset properties;

            enable = true;
            mountpoint = cfg.dataDir;
            requiredBy = ["open-webui.service"];

            restic = {
              inherit (cfg.zfs.restic) enable;
            };
          };
        };
      };
    };

    services = {
      open-webui = {
        enable = true;
        package = openWebuiPackage;
        host = cfg.listenAddress;
        port = cfg.listenPort;
        stateDir = cfg.dataDir;
        environmentFile = config.sops.secrets."open-webui/.env".path;

        environment =
          lib.optionalAttrs (cfg.inference.imageModel != null) {
            # Open WebUI resets its OPENAI_API_BASE_URL to api.openai.com
            # when the list holds no such address, so the image settings cannot
            # default to it. The key comes from the start wrapper.
            IMAGES_OPENAI_API_BASE_URL = cfg.inference.baseUrl;
            ENABLE_IMAGE_GENERATION = "True";
            IMAGE_GENERATION_ENGINE = "openai";
            IMAGE_GENERATION_MODEL = cfg.inference.imageModel;
            IMAGE_SIZE = "1024x1024";
          }
          // {
            # Setting `environment` replaces upstream's default attrset, so its
            # telemetry opt-outs have to be restated here.
            SCARF_NO_ANALYTICS = "True";
            DO_NOT_TRACK = "True";
            ANONYMIZED_TELEMETRY = "False";

            # Upstream sets http://localhost:<port>; OAuth redirects and links
            # need the public URL.
            WEBUI_URL = "https://${cfg.webDomain}";

            # Nix is the source of truth. In 0.13.x this bypasses the DB config
            # table entirely, so every admin-UI setting (web search, model
            # defaults, branding, ...) reverts to env/defaults on restart. The
            # oauth.* keys are env-only either way (OAUTH_PERSISTENT_ENABLED
            # defaults to false).
            ENABLE_PERSISTENT_CONFIG = "False";

            # Inference only through LiteLLM.
            ENABLE_OLLAMA_API = "False";
            ENABLE_OPENAI_API = "True";
            OPENAI_API_BASE_URL = cfg.inference.baseUrl;

            # Authentik OIDC is the only way in; the Authentik application's
            # bindings decide who can get an account.
            ENABLE_OAUTH_SIGNUP = "True";
            OAUTH_PROVIDER_NAME = "Authentik";
            OPENID_PROVIDER_URL = cfg.oidc.providerUrl;
            OAUTH_CLIENT_ID = cfg.oidc.clientId;
            OAUTH_SCOPES = "openid email profile";
            OAUTH_MERGE_ACCOUNTS_BY_EMAIL = "True";
            ENABLE_LOGIN_FORM = "False";
            ENABLE_PASSWORD_AUTH = "False";

            # Mirror the Authentik groups claim (kids/parents/homelab-admins)
            # into Open WebUI groups at every login, creating missing ones, so
            # per-model access can be granted by group. Group membership and
            # model access live in their own tables, not the config table, so
            # ENABLE_PERSISTENT_CONFIG = False doesn't reset them.
            ENABLE_OAUTH_GROUP_MANAGEMENT = "True";
            ENABLE_OAUTH_GROUP_CREATION = "True";
            OAUTH_GROUPS_CLAIM = "groups";

            # One LiteLLM key for everyone, but every request carries
            # X-OpenWebUI-User-Email, which LiteLLM maps to an end user
            # (user_header_mappings in modules/services/litellm) for per-person
            # spend.
            ENABLE_FORWARD_USER_INFO_HEADERS = "True";

            # Upstream defaults to "pending", which would leave every new OIDC
            # user waiting for manual approval. The first user becomes admin.
            DEFAULT_USER_ROLE = "user";
          };
      };

      caddy = lib.mkIf caddyEnabled {
        virtualHosts = {
          "${cfg.webDomain}" = {
            useACMEHost = config.networking.domain;
            extraConfig = ''
              reverse_proxy http://${cfg.listenAddress}:${toString cfg.listenPort}
            '';
          };
        };
      };
    };

    users = {
      users = {
        open-webui = {
          isSystemUser = true;
          group = "open-webui";
          uid = cfg.userId;
        };
      };

      groups = {
        open-webui = {
          gid = cfg.groupId;
        };
      };
    };

    systemd = lib.mkMerge [
      permSvc.systemd
      {
        services = {
          open-webui = {
            # Static user instead of upstream's DynamicUser so the UID stays
            # stable across ZFS snapshot and restic restores; StateDirectory
            # then resolves to /var/lib/open-webui, matching dataDir.
            serviceConfig = {
              DynamicUser = lib.mkForce false;
              User = "open-webui";
              Group = "open-webui";
            };
          };
        };
      }
      (lib.mkIf (hasMcp || hasImages) {
        services = {
          open-webui = {
            # TOOL_SERVER_CONNECTIONS (JSON that carries the key) and the
            # image key are set at start from the OPENAI_API_KEY the sops .env
            # already loads: they stay declared here, the key is not stored
            # twice, and nothing secret enters the store.
            serviceConfig = {
              ExecStart = lib.mkForce "${lib.getExe openWebuiWithKey} serve --host ${lib.escapeShellArg cfg.listenAddress} --port ${toString cfg.listenPort}";
            };
          };
        };
      })
    ];

    environment = persistenceHelpers.mkPersistenceDirs {
      inherit homelabCfg;
      zfsEnable = cfg.zfs.enable;
      directories = [cfg.dataDir];
    };
  };
}
