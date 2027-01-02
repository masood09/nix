# MCP servers behind LiteLLM's MCP gateway.
#
# Each server runs here as its own locked-down service on loopback, speaking
# Streamable HTTP, and LiteLLM (host networking) registers it and offers it
# at https://<litellm webDomain>/mcp. Clients (Claude Code, Pi,
# Open WebUI) authenticate with their own LiteLLM virtual key, and a
# key reaches a server only once it is granted it, so access is per client
# and revocable in one place. The servers' own credentials stay on mentat.
#
#   grafana: read-only fleet logs, metrics and alerts (mcp-grafana).
#     The service account has the Viewer role, and the server only registers
#     read tools: --disable-write drops create/update tools, --disable-api the
#     raw API passthrough that would bypass the tool limits. The query
#     guardrails reject queries that would scan too much (Loki: 24h and
#     100 GiB, Prometheus: 8 days and 11,000 points per series, the upstream
#     defaults). Usage reporting to Grafana Labs, on by default in 2.x, is off.
#     The package comes from nixpkgs-unstable: 26.05 stable had 0.14.0, which
#     can't read the token from a file and has no guardrails. 26.11 stable
#     matches unstable at 2.3.0, so the version reason is gone.
#
#   nixos: NixOS, Home Manager and nix-darwin option and package lookup,
#     package version history (mcp-nixos). It holds no credentials; it
#     queries public sources (search.nixos.org, the Home Manager and
#     nix-darwin option docs, NixHub, FlakeHub), so search terms leave the
#     network, nothing else. From its own flake (the mcp-nixos input), which
#     is ahead of nixpkgs.
#
#   homeassistant / homeassistant_admin: Home Assistant (ha-mcp), one
#     service registered twice. homeassistant is ha-mcp's /readonly endpoint,
#     which hides and blocks every write tool on that connection: states,
#     history, logs, automation traces and configs. homeassistant_admin is the
#     full endpoint, which can also create and change automations, scripts,
#     dashboards and helpers and restore backups; grant it only to the keys
#     that should change Home Assistant. Both act as one admin HA user, whose
#     token reaches the service through an env file (ha-mcp reads it only from
#     the environment). The settings web UI is off. From nixpkgs-unstable,
#     which 26.11 stable now matches at 9.1.0.
#
#   github: GitHub, read-only (GitHub's hosted MCP server, not a service
#     here). Its HTTP mode takes the token on every request, so it would pass
#     through LiteLLM either way, and the hosted one is always the latest
#     (nixpkgs lags at 1.14). Read-only three times over: the /readonly
#     endpoint, a fixed list of toolsets, and a fine-grained token with only
#     read permissions. Lockdown mode hides public issue and comment content
#     from users without push access, which narrows prompt injection through
#     the public repo. The token is LiteLLM's GITHUB_MCP_TOKEN, from sops.
#
#   searxng: web search and URL reading (mcp-searxng) through heartbeat's
#     SearXNG (modules/services/searxng), which Caddy serves to the server
#     VLAN, home and the tailnet only. URL reading fetches pages from here,
#     so internal destinations are refused twice: mcp-searxng blocks
#     loopback, private, tailnet and link-local addresses (and redirects to
#     them) itself, and systemd drops the service's traffic to every private
#     network except heartbeat, which it searches through. From
#     nixpkgs-unstable, which 26.11 stable now matches at 2.12.0.
#
# Loopback has no other gate: anything on mentat could call a server
# directly, which is acceptable while mentat runs only DNS, LiteLLM and the
# wake proxy. That matters most for homeassistant_admin, whose endpoint has
# no gate but the LiteLLM grant.
#
# Clients used to get every server a key can reach through one connection at
# https://<webDomain>/mcp, so enabling or disabling one enabled or disabled
# all of them. bundles splits them into named groups instead, and LiteLLM
# serves each group on its own endpoint: https://<webDomain>/mcp/<servers>
# (a comma-separated list of server names, and /mcp/<name>, is the documented
# per-server selection; it narrows what a key may reach, it never grants
# more). Clients then hold one connection per bundle, connected or
# disconnected on its own, and read-only work never loads the 117 Home
# Assistant tools. Keep the names free of '-', ',' and spaces.
{
  config,
  inputs,
  lib,
  outputs,
  pkgs,
  ...
}: let
  cfg = config.homelab.mcp;
  # Read the server list where it lives, not through cfg (homelab.mcp), so
  # defining homelab.mcp.bundles cannot recurse on itself.
  litellmCfg = config.homelab.services.litellm;
  grafana = outputs.nixosConfigurations.heartbeat.config.homelab.services.grafana;
  mcpGrafana = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.mcp-grafana;
  mcpNixos = inputs.mcp-nixos.packages.${pkgs.stdenv.hostPlatform.system}.mcp-nixos;
  # nixpkgs-unstable's ha-mcp 9.1.0 fails its own tests in the build sandbox, in
  # different files on each run (`_CommandSurface` has no attribute
  # `_resolve_registr...`, `vol` or `SERVER_ENTRY_UPDATE_FLUSH_DELAY_S`): tests
  # for its Home Assistant component share a stub that earlier tests leave
  # incomplete. Ignoring the failing files only moved the failures, so the suite
  # is skipped. Mentat runs only its web endpoint. Drop the override when
  # nixpkgs builds it again.
  haMcp = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.ha-mcp.overridePythonAttrs {doCheck = false;};
  mcpSearxng = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.mcp-searxng;
  heartbeat = outputs.nixosConfigurations.heartbeat.config;
  searxng = heartbeat.homelab.services.searxng;

  # Set once the servers above exist, so a server rename can't leave a bundle
  # naming a server LiteLLM no longer has (the assertion checks the rest).
  # One bundle per server, each named after it: a client can then connect to
  # any subset. Grouping servers into a shared bundle is a local override here
  # (obs = ["grafana" "nixos"]; the gateway serves /mcp/grafana,nixos).
  bundles = lib.mapAttrs (name: _: [name]) litellmCfg.mcpServers;

  # Each server is its own Registry identity, so the option and the number it
  # holds come from one identity name and cannot disagree.
  registry = import ../../lib/registry-option.nix {inherit lib;};
  mcpGrafanaRegistry = registry.forIdentity "mcp-grafana";
  mcpNixosRegistry = registry.forIdentity "mcp-nixos";
  mcpHomeAssistantRegistry = registry.forIdentity "mcp-homeassistant";
  mcpSearxngRegistry = registry.forIdentity "mcp-searxng";

  # heartbeat's address on mentat's own subnet (the server VLAN): the only
  # private destination mcp-searxng may reach. MagicDNS would resolve
  # SearXNG's domain to heartbeat's tailnet address, which stays blocked, so
  # mentat pins the domain to this one (networking.hosts below).
  subnetOf = address: lib.concatStringsSep "." (lib.take 3 (lib.splitString "." address));
  mentatSubnets = lib.concatMap (i: map (a: subnetOf a.address) i.ipv4.addresses) (lib.attrValues config.networking.interfaces);
  heartbeatLan = lib.head (lib.filter (a: lib.elem (subnetOf a) mentatSubnets) (
    lib.concatMap (i: map (a: a.address) i.ipv4.addresses) (lib.attrValues heartbeat.networking.interfaces)
  ));
  homeAssistant = outputs.nixosConfigurations.heartbeat.config.homelab.services.home-assistant;
  haEndpoint = "http://127.0.0.1:${toString cfg.homeassistant.port}/mcp";

  # Shared lockdown for the servers: no privileges, read-only system, network
  # only.
  hardening = {
    DynamicUser = true;
    CapabilityBoundingSet = [""];
    RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
    NoNewPrivileges = true;
    PrivateDevices = true;
    PrivateTmp = true;
    ProtectHome = true;
    ProtectSystem = "strict";
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectControlGroups = true;
    LockPersonality = true;
    MemoryDenyWriteExecute = true;
    RestrictNamespaces = true;
    RestrictRealtime = true;
    SystemCallArchitectures = "native";
  };
in {
  options = {
    homelab = {
      mcp = {
        grafana = {
          port = mcpGrafanaRegistry.option lib.types.port;
        };

        nixos = {
          port = mcpNixosRegistry.option lib.types.port;
        };

        homeassistant = {
          port = mcpHomeAssistantRegistry.option lib.types.port;
        };

        searxng = {
          port = mcpSearxngRegistry.option lib.types.port;
        };

        # Named groups of servers, offered to clients one connection per
        # group (see the header comment). Keyed by bundle name; the values are
        # names in homelab.services.litellm.mcpServers.
        bundles = lib.mkOption {
          type = lib.types.attrsOf (lib.types.listOf lib.types.str);
          default = {};
          example = {observability = ["grafana"];};
          description = ''
            MCP bundles LiteLLM exposes at https://<webDomain>/mcp/<servers>,
            so a client connects to the groups it wants instead of taking
            every server on one connection. Which bundles a client is offered
            is programs.litellm-mcp.bundles; a key without a bundle's grant
            gets nothing from it either way.
          '';
        };
      };
    };
  };

  config = {
    # Loopback ports, one per server, from each server's own identity.
    homelab = {
      mcp = {
        grafana = {
          port = mcpGrafanaRegistry.entry.ports.api.number;
        };

        nixos = {
          port = mcpNixosRegistry.entry.ports.api.number;
        };

        homeassistant = {
          port = mcpHomeAssistantRegistry.entry.ports.api.number;
        };

        searxng = {
          port = mcpSearxngRegistry.entry.ports.api.number;
        };
      };
    };

    assertions = [
      {
        assertion = lib.all (b: lib.all (s: litellmCfg.mcpServers ? ${s}) b) (lib.attrValues bundles);
        message = "homelab.mcp.bundles may only name servers in homelab.services.litellm.mcpServers.";
      }
      {
        # A bundle name is a URL path segment (https://<webDomain>/mcp/<name>)
        # and a client connection name.
        assertion = lib.all (n: builtins.match "[a-zA-Z0-9_]+" n != null) (lib.attrNames bundles);
        message = "homelab.mcp.bundles names may contain only letters, digits and '_'.";
      }
    ];

    # mcp-searxng reaches SearXNG over the server VLAN, the one private
    # destination its IPAddressAllow keeps open (see heartbeatLan).
    networking = {
      hosts = {
        ${heartbeatLan} = [searxng.webDomain];
      };
    };

    homelab = {
      mcp.bundles = bundles;

      services = {
        litellm = {
          mcpServers = {
            grafana = {
              url = "http://127.0.0.1:${toString cfg.grafana.port}/mcp";
              description = "Read-only logs (Loki), metrics (Prometheus), alert rules and dashboards of the homelab fleet, from Grafana.";
            };
            nixos = {
              url = "http://127.0.0.1:${toString cfg.nixos.port}/mcp";
              description = "NixOS, Home Manager and nix-darwin options, nixpkgs packages and their version history.";
            };
            homeassistant = {
              url = "${haEndpoint}/readonly";
              description = "Home Assistant, read-only: entity states, history, logs, automation traces and configuration.";
            };
            searxng = {
              url = "http://127.0.0.1:${toString cfg.searxng.port}/mcp";
              description = "Web search through the home SearXNG, and reading a web page as text or Markdown.";
            };
            github = {
              url = "https://api.githubcopilot.com/mcp/readonly";
              description = "GitHub, read-only: repositories, files, issues, pull requests and Actions runs.";
              bearerTokenEnv = "GITHUB_MCP_TOKEN";
              headers = {
                X-MCP-Toolsets = "context,repos,issues,pull_requests,actions";
                X-MCP-Readonly = "true";
                X-MCP-Lockdown = "true";
              };
            };
            homeassistant_admin = {
              url = haEndpoint;
              description = "Home Assistant with write access: also creates and changes automations, scripts, dashboards and helpers, and restores backups.";
            };
          };
        };
      };
    };

    systemd = {
      services = {
        mcp-grafana = {
          description = "Grafana MCP server (read-only) for LiteLLM's MCP gateway";
          wantedBy = ["multi-user.target"];
          after = ["network-online.target"];
          wants = ["network-online.target"];

          environment = {
            GRAFANA_URL = "https://${grafana.webDomain}";
            # %d is the credentials directory LoadCredential fills.
            GRAFANA_SERVICE_ACCOUNT_TOKEN_FILE = "%d/grafana-token";
          };

          serviceConfig =
            hardening
            // {
              ExecStart = lib.escapeShellArgs [
                (lib.getExe mcpGrafana)
                "-t"
                "streamable-http"
                "--address"
                "127.0.0.1:${toString cfg.grafana.port}"
                "--enabled-tools"
                (lib.concatStringsSep "," [
                  "search"
                  "datasource"
                  "prometheus"
                  "loki"
                  "alerting"
                  "dashboard"
                  "folder"
                  "annotations"
                  "navigation"
                ])
                "--disable-write"
                "--disable-api"
                "--loki-guardrail-mode"
                "enforce"
                "--prometheus-guardrail-mode"
                "enforce"
                "--usage-stats"
                "disabled"
              ];
              LoadCredential = ["grafana-token:${config.sops.secrets."grafana/mcp-token".path}"];
              Restart = "always";
              RestartSec = 5;
            };
        };

        mcp-nixos = {
          description = "NixOS MCP server (option and package lookup) for LiteLLM's MCP gateway";
          wantedBy = ["multi-user.target"];
          after = ["network-online.target"];
          wants = ["network-online.target"];

          environment = {
            MCP_NIXOS_TRANSPORT = "http";
            MCP_NIXOS_HOST = "127.0.0.1";
            MCP_NIXOS_PORT = toString cfg.nixos.port;
            # LiteLLM keeps no MCP session between requests.
            MCP_NIXOS_STATELESS_HTTP = "1";
            # Lookup caches, in the service's own cache directory.
            HOME = "/var/cache/mcp-nixos";
            XDG_CACHE_HOME = "/var/cache/mcp-nixos";
          };

          serviceConfig =
            hardening
            // {
              ExecStart = lib.getExe mcpNixos;
              CacheDirectory = "mcp-nixos";
              Restart = "always";
              RestartSec = 5;
            };
        };

        mcp-homeassistant = {
          description = "Home Assistant MCP server (ha-mcp) for LiteLLM's MCP gateway";
          wantedBy = ["multi-user.target"];
          after = ["network-online.target"];
          wants = ["network-online.target"];

          environment = {
            HOMEASSISTANT_URL = "https://${homeAssistant.webDomain}";
            MCP_HOST = "127.0.0.1";
            MCP_PORT = toString cfg.homeassistant.port;
            MCP_SECRET_PATH = "/mcp";
            HA_MCP_DISABLE_SETTINGS_UI = "1";
            # Edit backups and settings, in the service's own state directory.
            HOME = "/var/lib/mcp-homeassistant";
            XDG_DATA_HOME = "/var/lib/mcp-homeassistant";
            XDG_CONFIG_HOME = "/var/lib/mcp-homeassistant";
            XDG_CACHE_HOME = "/var/lib/mcp-homeassistant/cache";
          };

          serviceConfig =
            hardening
            // {
              ExecStart = lib.getExe' haMcp "ha-mcp-web";
              EnvironmentFile = config.sops.templates."ha-mcp.env".path;
              StateDirectory = "mcp-homeassistant";
              Restart = "always";
              RestartSec = 5;
            };
        };

        mcp-searxng = {
          description = "SearXNG MCP server (web search, URL reading) for LiteLLM's MCP gateway";
          wantedBy = ["multi-user.target"];
          after = ["network-online.target"];
          wants = ["network-online.target"];

          environment = {
            SEARXNG_URL = "https://${searxng.webDomain}";
            MCP_HTTP_HOST = "127.0.0.1";
            MCP_HTTP_PORT = toString cfg.searxng.port;
            # LiteLLM keeps no MCP session between requests.
            MCP_HTTP_STATELESS = "true";
            HOME = "/var/cache/mcp-searxng";
          };

          serviceConfig =
            hardening
            // {
              ExecStart = lib.getExe mcpSearxng;
              CacheDirectory = "mcp-searxng";
              # Node's JIT needs writable executable memory.
              MemoryDenyWriteExecute = false;
              # Second barrier behind mcp-searxng's own: no private
              # destination but loopback (LiteLLM's connections in) and
              # heartbeat (SearXNG), so a URL read can't reach the LAN, the
              # tailnet or link-local metadata services.
              IPAddressDeny = [
                "10.0.0.0/8"
                "172.16.0.0/12"
                "192.168.0.0/16"
                "100.64.0.0/10"
                "169.254.0.0/16"
                "fc00::/7"
                "fe80::/10"
              ];
              IPAddressAllow = [
                "localhost"
                "${heartbeatLan}/32"
              ];
              Restart = "always";
              RestartSec = 5;
            };
        };
      };
    };
  };
}
