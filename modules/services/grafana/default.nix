# Grafana — observability dashboards with Loki + Prometheus datasources.
# Authenticates via Authentik OIDC. Provisions Node Exporter and PostgreSQL
# dashboards as read-only on activation.
{
  config,
  lib,
  pkgs,
  ...
}: let
  homelabCfg = config.homelab;
  grafanaCfg = homelabCfg.services.grafana;
  caddyEnabled = config.services.caddy.enable;
  lokiCfg = homelabCfg.services.loki;
  prometheusEnabled = config.services.prometheus.enable;

  grafanaDataDir = lib.removeSuffix "/" (toString grafanaCfg.dataDir);

  customDashboards = import ./dashboards {inherit lib pkgs;};

  # Identity grafana's HTTP listener. The upstream option is written at normal
  # priority (not a read-only Registry option) so a host could still override
  # it; the Caddy vhost and ./alloy.nix both read the option back, so they move
  # with the table.
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "grafana";

  persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};
  systemdHelpers = import ../../../lib/systemd-helpers.nix {inherit lib pkgs;};
  permSvc = systemdHelpers.mkPermissionService {
    name = "grafana";
    dataDir = grafanaDataDir;
    user = "grafana";
    group = "grafana";
    mainServices = ["grafana"];
    zfs = {
      inherit (grafanaCfg.zfs) enable;
      datasetServiceName = "zfs-dataset-grafana";
    };
  };
in {
  imports = [
    ./alloy.nix
    ./options.nix
  ];

  config = lib.mkIf grafanaCfg.enable {
    # ZFS dataset for dataDir
    homelab = {
      zfs = {
        datasets = {
          grafana = lib.mkIf grafanaCfg.zfs.enable {
            inherit (grafanaCfg.zfs) dataset properties;

            enable = true;
            mountpoint = grafanaDataDir;

            requiredBy = [
              "grafana.service"
            ];

            restic = {
              enable = false;
            };
          };
        };
      };
    };

    services = {
      grafana = {
        enable = true;

        provision = {
          enable = true;

          datasources = {
            settings = {
              # The Prometheus datasource carries a stable uid ("prometheus")
              # so alert rules can reference it. On a fresh Grafana this applies
              # directly; a pre-existing datasource was reconciled once out of
              # band.
              datasources =
                lib.optionals lokiCfg.enable [
                  {
                    name = "Loki";
                    type = "loki";
                    access = "proxy";
                    url = "http://127.0.0.1:${toString lokiCfg.listenPort}";
                  }
                ]
                ++ lib.optionals prometheusEnabled [
                  {
                    name = "Prometheus";
                    type = "prometheus";
                    uid = "prometheus";
                    access = "proxy";
                    url = "http://127.0.0.1:${toString config.services.prometheus.port}";
                  }
                ];
            };
          };

          dashboards = {
            settings = {
              providers = let
                makeReadOnly = x:
                  lib.pipe x [
                    builtins.readFile
                    builtins.fromJSON
                    (x: x // {editable = false;})
                    builtins.toJSON
                    (pkgs.writeText (builtins.baseNameOf x))
                  ];
              in [
                {
                  name = "PostgreSQL";
                  type = "file";
                  url = "https://grafana.com/api/dashboards/9628/revisions/8/download";
                  options = {
                    path = makeReadOnly ./dashboards/postgresql.json;
                  };
                }
                {
                  name = "Fleet Overview";
                  type = "file";
                  options = {
                    path = customDashboards.fleet;
                  };
                }
                {
                  name = "Storage & Hardware";
                  type = "file";
                  options = {
                    path = customDashboards.storage;
                  };
                }
                {
                  name = "Host Info";
                  type = "file";
                  options = {
                    path = customDashboards.hostInfo;
                  };
                }
              ];
            };
          };

          # Discord alerting: three severity-scoped contact points, routed by
          # the `severity` label. Webhook URLs come from the grafana/
          # discord-webhooks.env secret (EnvironmentFile below) via $__env, so
          # they never land in the Nix store.
          alerting = lib.mkIf grafanaCfg.discord.enable {
            contactPoints = {
              settings = {
                apiVersion = 1;
                contactPoints = let
                  mkDiscord = name: envVar: {
                    orgId = 1;
                    inherit name;
                    receivers = [
                      {
                        uid = lib.replaceStrings ["-"] ["_"] name;
                        type = "discord";
                        settings = {
                          url = "$__env{${envVar}}";
                          use_discord_username = true;
                        };
                      }
                    ];
                  };
                in [
                  (mkDiscord "discord-critical" "DISCORD_CRITICAL_WEBHOOK")
                  (mkDiscord "discord-warning" "DISCORD_WARNING_WEBHOOK")
                  (mkDiscord "discord-events" "DISCORD_EVENTS_WEBHOOK")
                ];
              };
            };

            policies = {
              settings = {
                apiVersion = 1;
                policies = [
                  {
                    orgId = 1;
                    receiver = "discord-warning";
                    group_by = ["grafana_folder" "alertname"];
                    routes = [
                      {
                        receiver = "discord-critical";
                        object_matchers = [["severity" "=" "critical"]];
                      }
                      {
                        receiver = "discord-warning";
                        object_matchers = [["severity" "=" "warning"]];
                      }
                      {
                        receiver = "discord-events";
                        object_matchers = [["severity" "=" "info"]];
                      }
                    ];
                  }
                ];
              };
            };

            rules = {
              settings = import ./alerting-rules.nix {inherit lib;};
            };
          };
        };

        settings = {
          dashboards = {
            # Land on Fleet Overview instead of Grafana's default landing
            # page — the whole point of the status board is to be the first
            # thing you see.
            default_home_dashboard_path = toString customDashboards.fleet;
          };

          # nixos-26.05 removed Grafana's built-in default secret_key (used to
          # sign auth cookies / encrypt DB-stored secrets) and now asserts it be
          # set explicitly. Sourced from sops per machine via the $__file
          # provider; declare the `grafana/secret-key` secret in each Grafana
          # machine's _secrets.nix.
          security = {
            secret_key = "$__file{${
              config.sops.secrets."grafana/secret-key".path
            }}";

            # Local break-glass admin so Grafana stays reachable when Authentik
            # is down (the very thing you may be using Grafana to debug).
            # Password from sops — declare grafana/admin-password in each Grafana
            # host's _secrets.nix. NOTE: Grafana only applies admin_password when
            # it first creates the admin user; on an already-initialised install
            # seed it once with `grafana-cli admin reset-admin-password`.
            admin_user = "admin";
            admin_password = "$__file{${
              config.sops.secrets."grafana/admin-password".path
            }}";
          };

          auth = {
            signout_redirect_url = "https://${grafanaCfg.oauth.providerHost}/application/o/grafana/end-session/";

            # Do not auto-redirect to Authentik: render the login page with the
            # local username/password form AND the "Sign in with authentik"
            # button, so the local admin is always a usable fallback. Keep the
            # login form explicitly enabled against future regressions.
            oauth_auto_login = false;
            disable_login_form = false;
          };

          "auth.generic_oauth" = {
            name = "authentik";
            enabled = true;
            client_id = grafanaCfg.oauth.clientId;
            client_secret = "$__file{${
              config.sops.secrets."grafana/authentik-client-secret".path
            }}";
            inherit (grafanaCfg.oauth) scopes;
            auth_url = "https://${grafanaCfg.oauth.providerHost}/application/o/authorize/";
            token_url = "https://${grafanaCfg.oauth.providerHost}/application/o/token/";
            api_url = "https://${grafanaCfg.oauth.providerHost}/application/o/userinfo/";
            role_attribute_path = grafanaCfg.oauth.roleAttributePath;
          };

          analytics = {
            reporting_enabled = false;
          };

          server = {
            http_port = registry.entry.ports.http.number;
            enforce_domain = true;
            enable_gzip = true;
            domain = grafanaCfg.webDomain;
            root_url = "https://${grafanaCfg.webDomain}/";
          };
        };
      };

      # Caddy reverse proxy with auth except /ready
      caddy = lib.mkIf caddyEnabled {
        virtualHosts = {
          "${grafanaCfg.webDomain}" = {
            useACMEHost = config.networking.domain;

            extraConfig = ''
              reverse_proxy http://127.0.0.1:${toString config.services.grafana.settings.server.http_port}
            '';
          };
        };
      };
    };

    systemd = lib.mkMerge [
      permSvc.systemd
      (lib.mkIf grafanaCfg.discord.enable {
        services = {
          grafana = {
            serviceConfig = {
              # Discord webhook URLs for the provisioned contact points ($__env).
              EnvironmentFile = [config.sops.secrets."grafana/discord-webhooks.env".path];
            };
          };
        };
      })
    ];

    environment = persistenceHelpers.mkPersistenceDirs {
      inherit homelabCfg;
      zfsEnable = grafanaCfg.zfs.enable;
      directories = [grafanaDataDir];
    };
  };
}
