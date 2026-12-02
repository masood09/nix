# Authentik — identity provider (SSO/OIDC) for all homelab services.
# Integrates with Caddy reverse proxy, PostgreSQL, and Alloy log filtering.
{
  config,
  lib,
  pkgs,
  ...
}: let
  authentikCfg = config.homelab.services.authentik;
  caddyEnabled = config.homelab.services.caddy.enable;
  postgresqlEnabled = config.homelab.services.postgresql.enable;
  postgresqlBackupEnabled = config.homelab.services.postgresql.backup.enable;
  alloyEnabled = config.homelab.services.alloy.enable;

  # Authentik's listen ports. The server's own listeners are set in the host's
  # sops environment file; what this module writes is the worker's pair, the
  # Caddy upstream and the metrics scrape target.
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "authentik";
in {
  imports = [
    ./alloy.nix
    ./options.nix
  ];

  config = lib.mkIf authentikCfg.enable {
    assertions = [
      {
        assertion = postgresqlEnabled;
        message = "Authentik requires PostgreSQL (homelab.services.postgresql.enable)";
      }
    ];
    services = {
      authentik = {
        inherit (authentikCfg) enable;

        environmentFile = config.sops.secrets."authentik/.env".path;

        settings = {
          disable_startup_analytics = true;
          avatars = "initials";
        };
      };

      authentik-ldap = lib.mkIf authentikCfg.ldapOutpost.enable {
        enable = true;
        environmentFile = config.sops.secrets."authentik/ldap-outpost.env".path;
      };

      caddy = lib.mkIf caddyEnabled {
        virtualHosts = let
          # authentik 2026.8.x serves the app only on its HTTPS listener (:9443);
          # the plain-HTTP :9000 listener returns empty 200s for every route.
          # Proxy to :9443 and skip verification of authentik's internal
          # self-signed cert (the upstream authentik-nix nginx example does the same).
          # Shared verbatim with forwardAuthHosts below — the embedded outpost dispatches
          # by Host header internally, so every SSO-fronted app domain needs the exact
          # same proxy target, not just webDomain.
          #
          # header_up Host {host}: for HTTPS upstreams Caddy rewrites Host to the
          # upstream address (127.0.0.1:9443) and moves the real name to
          # X-Forwarded-Host. The embedded outpost still picks the right provider,
          # but it passes the inbound Host on to the backend, so proxy-mode apps saw
          # "Host: 127.0.0.1:9443" (qBittorrent's Host validation rejected it with a
          # 401 after login). Keep the original Host, as authentik's own
          # reverse-proxy examples do.
          vhost = {
            useACMEHost = config.networking.domain;
            extraConfig = ''
              reverse_proxy https://127.0.0.1:${toString registry.entry.ports.http.number} {
                header_up Host {host}
                transport http {
                  tls_insecure_skip_verify
                }
              }
            '';
          };
        in
          {
            "${authentikCfg.webDomain}" = vhost;
          }
          // lib.genAttrs authentikCfg.forwardAuthHosts (_: vhost);
      };

      postgresqlBackup = lib.mkIf (postgresqlEnabled && postgresqlBackupEnabled) {
        databases = [
          "authentik"
        ];
      };
    };

    # The shared environment file contains the server listener values. Since
    # authentik 2026.8, systemd's EnvironmentFile overrides authentik-nix's
    # dedicated worker ports, causing the worker to occupy 9000/9300 before
    # the server starts and leaving the server in an address-in-use loop.
    systemd.services.authentik-worker.serviceConfig.EnvironmentFile = lib.mkForce [
      config.sops.secrets."authentik/.env".path
      (pkgs.writeText "authentik-worker-listeners.env" ''
        AUTHENTIK_LISTEN__HTTP=127.0.0.1:${toString registry.entry.ports.workerHttp.number}
        AUTHENTIK_LISTEN__METRICS=127.0.0.1:${toString registry.entry.ports.workerMetrics.number}
      '')
    ];

    # -------------------------
    # Loki drop rules (Alloy)
    # -------------------------
    homelab = {
      services = {
        alloy = {
          loki = {
            systemd = {
              dropRules = lib.mkIf alloyEnabled (lib.mkAfter [
                {
                  name = "authentik: drop /-/health/live/ 200";
                  unit = "authentik.service";
                  expression = ".*\"event\"\\s*:\\s*\"/-/health/live/\".*\"status\"\\s*:\\s*200.*";
                }
                {
                  name = "authentik: drop /-/metrics/ 200";
                  unit = "authentik.service";
                  expression = ".*\"event\"\\s*:\\s*\"/-/metrics/\".*\"status\"\\s*:\\s*200.*";
                }
              ]);
            };
          };
        };
      };
    };
  };
}
