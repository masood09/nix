# Karakeep — bookmark/read-later manager with AI summarization.
# Authenticates via Authentik OIDC with password auth disabled.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  homelabCfg = config.homelab;
  cfg = homelabCfg.services.karakeep;
  caddyEnabled = config.services.caddy.enable;
  karakeepPackage = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.karakeep;

  persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};
  systemdHelpers = import ../../../lib/systemd-helpers.nix {inherit lib pkgs;};
  permSvc = systemdHelpers.mkPermissionService {
    name = "karakeep";
    inherit (cfg) dataDir;
    user = "karakeep";
    group = "karakeep";
    mainServices = ["karakeep-init" "karakeep-workers" "karakeep-web"];
    zfs = {
      inherit (cfg.zfs) enable;
      datasetServiceName = "zfs-dataset-karakeep";
    };
  };
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "karakeep";
  # Karakeep's search backend is its own identity: identity meilisearch's API port.
  meilisearchRegistry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "meilisearch";
in {
  imports = [
    ./options.nix
  ];

  config = lib.mkIf cfg.enable {
    # ZFS dataset for dataDir
    homelab = {
      zfs = {
        datasets = {
          karakeep = lib.mkIf cfg.zfs.enable {
            inherit (cfg.zfs) dataset properties;

            enable = true;
            mountpoint = cfg.dataDir;

            requiredBy = [
              "karakeep.service"
            ];

            restic = {
              enable = true;
            };
          };
        };
      };
    };

    services = {
      karakeep = {
        enable = true;

        # NixOS 26.05 packages Karakeep with unsupported pnpm 9. Use the
        # supported package from the pinned unstable input.
        package = karakeepPackage;

        # Chromium's remote debugging port; the web and worker units connect to
        # it. The upstream option cannot be read-only, so a host could still move
        # it.
        browser = {
          port = registry.entry.ports.chromeDebugging.number;
        };

        environmentFile = config.sops.secrets."karakeep/.env".path;

        extraEnvironment = {
          PORT = toString cfg.listenPort;
          DISABLE_NEW_RELEASE_CHECK = "true";

          NEXTAUTH_URL = "https://${cfg.webDomain}";

          OAUTH_CLIENT_ID = cfg.oauth.clientId;
          OAUTH_WELLKNOWN_URL = "https://${cfg.oauth.providerHost}/application/o/karakeep/.well-known/openid-configuration";
          OAUTH_PROVIDER_NAME = "authentik";
          OAUTH_ALLOW_DANGEROUS_EMAIL_ACCOUNT_LINKING = "true";
          DISABLE_PASSWORD_AUTH = "true";

          # Inference through the LiteLLM gateway. OPENAI_API_KEY (Karakeep's
          # LiteLLM virtual key) stays in the sops .env with the other
          # *_KEY/*_SECRET values. systemd lets EnvironmentFile override these,
          # so a value left in the .env still wins over the one set here.
          OPENAI_BASE_URL = cfg.inference.baseUrl;
          INFERENCE_TEXT_MODEL = cfg.inference.model;
          INFERENCE_IMAGE_MODEL = cfg.inference.model;
          INFERENCE_JOB_TIMEOUT_SEC = toString cfg.inference.jobTimeoutSec;
          INFERENCE_CONTEXT_LENGTH = toString cfg.inference.contextLength;
          INFERENCE_MAX_OUTPUT_TOKENS = toString cfg.inference.maxOutputTokens;
          INFERENCE_ENABLE_AUTO_SUMMARIZATION = "true";

          # The gateway offers no embedding model, so embedding generation
          # (and the semantic search that depends on it) stays off.
          EMBEDDING_ENABLE_AUTO_INDEXING = "false";
        };
      };

      meilisearch = {
        listenPort = meilisearchRegistry.entry.ports.api.number;

        settings = {
          no_analytics = true;
        };
      };

      caddy = lib.mkIf caddyEnabled {
        virtualHosts = {
          "${cfg.webDomain}" = {
            useACMEHost = config.networking.domain;

            extraConfig = ''
              reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
            '';
          };
        };
      };
    };

    users = {
      users = {
        karakeep = {
          isSystemUser = true;
          group = "karakeep";
          uid = cfg.userId;
        };
      };

      groups = {
        karakeep = {
          gid = cfg.groupId;
        };
      };
    };

    inherit (permSvc) systemd;

    environment = persistenceHelpers.mkPersistenceDirs {
      inherit homelabCfg;
      zfsEnable = cfg.zfs.enable;
      directories = [cfg.dataDir];
    };

    networking = {
      firewall = lib.mkIf cfg.openFirewall {
        allowedTCPPorts = [
          cfg.listenPort
        ];
      };
    };
  };
}
