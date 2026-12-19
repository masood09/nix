# Caddy — reverse proxy with automatic HTTPS via ACME (Cloudflare DNS challenge).
# Provisions a wildcard cert for *.domain and individual service virtualHosts
# are added by each service module when caddy is enabled.
{
  config,
  lib,
  ...
}: let
  homelabCfg = config.homelab;
  caddyEnabled = homelabCfg.services.caddy.enable;
  acmeCfg = homelabCfg.services.acme;
  persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};

  # Identity caddy's listener numbers: the two ports every vhost lands on, and
  # the admin API, which also serves /metrics and is ./alloy.nix's scrape
  # target. There is no `services.caddy.admin` option in nixpkgs, so the admin
  # address goes into the Caddyfile's global options at normal priority.
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "caddy";
in {
  imports = [
    ./alloy.nix
    ./options.nix
  ];

  config = lib.mkIf caddyEnabled {
    services = {
      caddy = {
        enable = true;

        httpPort = registry.entry.ports.redirect.number;
        httpsPort = registry.entry.ports.tls.number;

        # Global options:
        #  - `admin` names the admin API listener, so the port identity caddy's
        #    `admin` row allocates is written once here rather than left to
        #    Caddy's built-in default.
        #  - `metrics` exposes Prometheus metrics on that admin endpoint
        #    (/metrics); `per_host` adds a host label so request
        #    rate / status classes / latency break down per virtualHost. Scraped
        #    by ./alloy.nix.
        #  - The `access_journal` named logger tees every site's access log to
        #    stderr as JSON, so it lands in the caddy.service journal and is
        #    shipped to Loki by the existing loki.source.journal. NixOS already
        #    writes per-host access logs to files under services.caddy.logDir
        #    (/var/log/caddy); this is additive — the `include` sink captures the
        #    same http.log.access.* entries without touching the 18 per-vhost
        #    definitions or their file loggers.
        globalConfig = ''
          admin localhost:${toString registry.entry.ports.admin.number}

          metrics {
            per_host
          }

          log access_journal {
            output stderr
            format json
            include http.log.access
          }
        '';
      };
    };

    # lego 5 compares the names it is asked for with those in the stored
    # certificate, counting repeats. A name listed twice (the certificate's own
    # domain is always requested, so it must not be in extraDomainNames) never
    # matches, so every run orders a new certificate until Let's Encrypt's
    # weekly limit for identical certificates blocks the whole fleet.
    assertions =
      lib.mapAttrsToList (name: cert: {
        assertion = lib.allUnique ([cert.domain] ++ cert.extraDomainNames);
        message = "security.acme.certs.\"${name}\" requests a name more than once: ${lib.concatStringsSep ", " ([cert.domain] ++ cert.extraDomainNames)}. Leave the certificate's own domain out of extraDomainNames, and declare each extra name in one place.";
      })
      config.security.acme.certs;

    security = {
      acme = {
        acceptTerms = true;

        defaults = {
          email = "letsencrypt@${config.networking.domain}";
          dnsProvider = "cloudflare";

          # nixpkgs 26.11 split lego's dnsPropagationCheck into
          # dnsAuthoritativePropagationCheck (the zone's own nameservers, on by
          # default) and dnsRecursivePropagationCheck (local resolvers, off by
          # default: querying them caches the TXT record that is not there yet
          # negatively). Off is still what the fleet wants, written explicitly so
          # an upstream default change can't turn it on by itself. dnsResolver
          # feeds lego's CNAME resolving, apex determination and the checks.
          # Hosts passing extraLegoFlags with --dns.propagation.wait skip both
          # checks and wait a fixed time instead.
          dnsRecursivePropagationCheck = false;
          dnsResolver = "1.1.1.1:53";
          credentialFiles = {
            "CLOUDFLARE_DNS_API_TOKEN_FILE" = homelabCfg.services.acme.cloudflareAPIKeyPath;
          };
        };

        certs = {
          ${config.networking.domain} = {
            extraDomainNames = [
              "*.${config.networking.domain}"
            ];
          };
        };
      };
    };

    # ZFS-managed ACME state dir
    homelab = {
      zfs = {
        datasets = {
          acme = lib.mkIf acmeCfg.zfs.enable {
            inherit (acmeCfg.zfs) dataset properties;

            enable = true;
            mountpoint = "/var/lib/acme";

            # Ensure it exists before units that might touch ACME state
            requiredBy = [
              "caddy.service"
              "acme.service"
            ];
          };
        };
      };

      # Drop health-check probes from the access logs before they reach Loki.
      # Blackbox and Uptime-Kuma hit every public vhost on a short interval
      # (~1.8k req/h combined, ~11% of Caddy's access-log volume) — pure noise.
      # Matched by their distinctive User-Agents, so real requests to the same
      # health paths are kept.
      services = {
        alloy = {
          loki = {
            systemd = {
              dropRules = lib.mkAfter [
                {
                  name = "caddy: drop blackbox / uptime-kuma health-check probes";
                  unit = "caddy.service";
                  expression = "(Blackbox-Exporter|Uptime-Kuma)/";
                }
              ];
            };
          };
        };
      };
    };

    # Make systemd enforce the mount is present
    systemd = {
      services = lib.mkIf acmeCfg.zfs.enable {
        caddy = {
          # Unit-level ordering / mount requirements
          unitConfig = {
            RequiresMountsFor = ["/var/lib/acme"];
          };

          requires = ["zfs-dataset-acme.service"];
          after = ["zfs-dataset-acme.service"];
        };

        acme-setup = {
          # Unit-level ordering / mount requirements
          unitConfig = {
            RequiresMountsFor = ["/var/lib/acme"];
          };

          requires = ["zfs-dataset-acme.service"];
          after = ["zfs-dataset-acme.service"];
        };
      };
    };

    environment = persistenceHelpers.mkPersistenceDirs {
      inherit homelabCfg;
      zfsEnable = acmeCfg.zfs.enable;
      directories = ["/var/lib/acme"];
    };

    networking = {
      firewall = {
        allowedTCPPorts = [
          80
          443
        ];
      };
    };
  };
}
