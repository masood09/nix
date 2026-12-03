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

  # Authentik's listen ports: the server's three listeners, the worker's pair,
  # the LDAP outpost's metrics listener, the Caddy upstream and the metrics
  # scrape target all come from identity authentik's entry.
  #
  # The server's own listeners are plain upstream options, so normal priority:
  # authentik-nix declares options for the worker pair and for each outpost's
  # metrics listener, but not for the server, which reads `listen.http`,
  # `listen.https` and `listen.metrics` out of `services.authentik.settings`
  # (freeform YAML rendered to /etc/authentik/config.yml). The read-only helper
  # cannot cover them: it declares a `homelab.*` option this module owns, and
  # `settings` is upstream's, holding authentik-nix's own definitions too (its
  # `listen.trusted_proxy_cidrs` when that nginx is on).
  #
  # Reverting these three hands the listeners back to authentik's defaults,
  # which bind every interface (`[::]:9000`, `[::]:9443`, `[::]:9300` in its
  # default.yml) and leave the firewall as the only thing keeping them loopback.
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

          # The names cross over: authentik's plain `listen.http` is the health
          # listener the table calls `health`, and `listen.https` is the
          # application the table calls `http`.
          #
          # Loopback, matching the table's notes. authentik reads its environment
          # *after* the config file, so an `AUTHENTIK_LISTEN__*` line in the
          # host's environment file outranks these: the file must carry no line
          # restating 9000, 9443 or 9300.
          #
          # One-element lists, as authentik's own default.yml writes them. Its
          # config loader parses these keys as lists and splits a scalar only for
          # the `AUTHENTIK_LISTEN__*` environment names, so a bare string here
          # would fail to deserialize.
          listen = {
            http = ["127.0.0.1:${toString registry.entry.ports.health.number}"];
            https = ["127.0.0.1:${toString registry.entry.ports.http.number}"];
            metrics = ["127.0.0.1:${toString registry.entry.ports.metrics.number}"];
          };
        };
      };

      authentik-ldap = lib.mkIf authentikCfg.ldapOutpost.enable {
        enable = true;
        environmentFile = config.sops.secrets."authentik/ldap-outpost.env".path;

        # The outpost's own metrics listener. Its LDAP listener is the table's
        # `ldap` row, which no option exposes: authentik's default.yml puts it
        # on the wire, and the outpost has to answer on the tailnet interface,
        # so only the metrics side is pinned here.
        listenMetrics = "127.0.0.1:${toString registry.entry.ports.ldapMetrics.number}";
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

    # The worker's pair still needs its own EnvironmentFile, listed after the
    # host's secret file. authentik-nix writes the worker's ports as unit
    # Environment=, and since authentik 2026.8 a systemd EnvironmentFile
    # outranks those, so a worker picking the server's 9000/9300 out of the
    # environment file occupies them before the server starts and leaves the
    # server in an address-in-use loop. The last file listed wins whatever the
    # secret file holds; the server's own listeners go through `settings` above.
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
