# The fleet Registry: every port, UID and GID the NixOS hosts claim. Terms are
# defined in GLOSSARY.md. docs/service-registry.org is generated from this file:
# run `just registry` after changing it. `just preflight` fails on a collision, a
# number outside its Block, or a stale listing. Every NixOS host also asserts that
# this table holds each port it opens and each uid and gid it pins
# (registry-coverage.nix).
#
# Plain data: nothing here reads `config` or `lib`. NixOS modules `import` it by
# relative path, and everything else reads the flake output `lib.registry`,
# which adds `derived` (next free number per Block, and who claims each number).
# work-okta is not in the Registry.
#
# Stable interface, which modules and other consumers may rely on:
#   - Identity key: the `homelab.services.<name>` attribute name where such a
#     module exists. Otherwise the upstream service name, or the username for a
#     human. A second instance needing different numbers is a new identity.
#   - Paths: `identities.<id>.ports.<role>.{number|range}`, and
#     `identities.<id>.{uid|gid}.number`. An `assigned` identity sets only `uid`
#     and its GID is the same number. `gid` is only for an upstream split or a
#     group with no user.
#   - Reserved roles: `http` is the port a reverse proxy sends traffic to, and
#     `metrics` is the port a scraper polls. Other role names are free-form.
#   - The flake output name `lib.registry`.
# `blocks`, `exceptions` and `derived` may change freely.
#
# `origin` is "assigned" for a number drawn from one of the Blocks below. Every
# other number is "upstream", including long-standing choices that no Block
# covers, such as SSH on 22222.
{
  blocks = {
    humanIds = {
      space = "ids";
      from = 1000;
      to = 2999;
      description = "Human accounts; unique fleet-wide, so a UID never means a different person on another machine";
    };
    serviceIds = {
      space = "ids";
      from = 3000;
      to = 3999;
      description = "Service users; the UID always equals the GID";
    };
    appPorts = {
      space = "ports";
      from = 8900;
      to = 8999;
      description = "Application services this repo assigns a port to";
    };
  };

  # NixOS hands these IDs to accounts that pin none.
  dynamicRange = {
    from = 400;
    to = 999;
  };

  identities = {
    actual = {
      ports = {
        http = {
          number = 8919;
          protocols = ["tcp"];
          origin = "assigned";
          note = "heartbeat; loopback behind Caddy";
        };
      };
      uid = {
        number = 3019;
        origin = "assigned";
        note = "Actual Budget personal finance (heartbeat)";
      };
    };
    alloy = {
      ports = {
        metrics = {
          number = 12345;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default";
        };
      };
      uid = {
        number = 3000;
        origin = "assigned";
        note = "Grafana telemetry agent (logs/metrics shipping)";
      };
    };
    attic = {
      ports = {
        http = {
          number = 8900;
          protocols = ["tcp"];
          origin = "assigned";
          note = "guild; 127.0.0.1 only, behind Caddy (cache.<domain>)";
        };
      };
      uid = {
        number = 3025;
        origin = "assigned";
        note = "Attic binary cache (guild)";
      };
    };
    aurral = {
      ports = {
        http = {
          number = 8915;
          protocols = ["tcp"];
          origin = "assigned";
          note = "Music discovery and playlist manager";
        };
      };
      uid = {
        number = 3015;
        origin = "assigned";
        note = "Music discovery and playlist manager";
      };
    };
    authentik = {
      ports = {
        health = {
          number = 9000;
          protocols = ["tcp"];
          origin = "upstream";
          note = "127.0.0.1 only; server listener";
        };
        workerHttp = {
          number = 9001;
          protocols = ["tcp"];
          origin = "upstream";
          note = "127.0.0.1 only; worker listener";
        };
        metrics = {
          number = 9300;
          protocols = ["tcp"];
          origin = "upstream";
          note = "127.0.0.1 only; server metrics";
        };
        workerMetrics = {
          number = 9301;
          protocols = ["tcp"];
          origin = "upstream";
          note = "127.0.0.1 only; worker metrics";
        };
        http = {
          number = 9443;
          protocols = ["tcp"];
          origin = "upstream";
          note = "127.0.0.1 only; server application";
        };
        ldap = {
          number = 3389;
          protocols = ["tcp"];
          origin = "upstream";
          note = "LDAP outpost; opened on tailscale0 only (accesscontrolsystem)";
        };
        ldapMetrics = {
          number = 9302;
          protocols = ["tcp"];
          origin = "upstream";
          note = "127.0.0.1 only; LDAP outpost metrics";
        };
      };
    };
    avahi = {
      ports = {
        mdns = {
          number = 5353;
          protocols = ["udp"];
          origin = "upstream";
          note = "mDNS on usul, for printer discovery; nixpkgs' Avahi hardcodes 5353 in its firewall rule, so no option can read this row";
        };
      };
    };
    babybuddy = {
      ports = {
        http = {
          number = 8903;
          protocols = ["tcp"];
          origin = "assigned";
          note = "Podman container";
        };
      };
      uid = {
        number = 3004;
        origin = "assigned";
        note = "Baby tracking app (Podman container)";
      };
    };
    blackbox-exporter = {
      ports = {
        metrics = {
          number = 9115;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default; watcher host";
        };
      };
    };
    blocky = {
      ports = {
        dns = {
          number = 53;
          protocols = ["tcp" "udp"];
          origin = "upstream";
          note = "TCP + UDP";
        };
        metrics = {
          number = 4000;
          protocols = ["tcp"];
          origin = "upstream";
        };
        unbound = {
          number = 5335;
          protocols = ["tcp" "udp"];
          origin = "upstream";
          note = "Localhost only (Blocky upstream)";
        };
      };
      uid = {
        number = 3009;
        origin = "assigned";
        note = "Recursive DNS resolver (upstream for Blocky); the =unbound= user";
      };
    };
    caddy = {
      ports = {
        redirect = {
          number = 80;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Redirects to HTTPS";
        };
        tls = {
          number = 443;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Reverse proxy for all service vhosts";
        };
        admin = {
          number = 2019;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Localhost only; /metrics scrape target";
        };
      };
    };
    console-mode = {
      uid = {
        number = 3021;
        origin = "assigned";
        note = "Gaming/inference mode controller (ixian)";
      };
    };
    flaresolverr = {
      ports = {
        api = {
          number = 8191;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Localhost only; Prowlarr indexer proxy";
        };
      };
    };
    garage = {
      ports = {
        s3 = {
          number = 3900;
          protocols = ["tcp"];
          origin = "upstream";
        };
        rpc = {
          number = 3901;
          protocols = ["tcp"];
          origin = "upstream";
        };
        admin = {
          number = 3903;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Also serves /metrics";
        };
      };
      uid = {
        number = 3006;
        origin = "assigned";
        note = "S3-compatible distributed object storage";
      };
    };
    grafana = {
      ports = {
        http = {
          number = 3000;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default. Also serves /metrics";
        };
      };
    };
    headscale = {
      ports = {
        http = {
          number = 8080;
          protocols = ["tcp"];
          origin = "upstream";
        };
        metrics = {
          number = 9091;
          protocols = ["tcp"];
          origin = "upstream";
        };
        headplane = {
          number = 8909;
          protocols = ["tcp"];
          origin = "assigned";
        };
        pendingHttp = {
          number = 8917;
          protocols = ["tcp"];
          origin = "assigned";
          note = "Reserved — code-review finding 9; still on 8080";
        };
      };
    };
    hermes = {
      uid = {
        number = 3017;
        origin = "assigned";
        note = "Retired: Hermes Agent gateway, removed 2026-11-17; do not reuse";
      };
    };
    home-assistant = {
      ports = {
        http = {
          number = 8920;
          protocols = ["tcp"];
          origin = "assigned";
          note = "heartbeat; Podman, host network, loopback behind Caddy";
        };
        mdns = {
          number = 5353;
          protocols = ["udp"];
          origin = "upstream";
          note = "UDP; heartbeat LAN interface only (openFirewall)";
        };
        homekit = {
          number = 21063;
          protocols = ["tcp"];
          origin = "upstream";
          note = "TCP; heartbeat LAN interface only (openFirewall)";
        };
      };
    };
    immich = {
      ports = {
        http = {
          number = 2283;
          protocols = ["tcp"];
          origin = "upstream";
        };
        metrics = {
          number = 8081;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Localhost; IMMICH_API_METRICS_PORT";
        };
        microservicesMetrics = {
          number = 8082;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Localhost; OTEL job metrics";
        };
        machineLearning = {
          number = 3003;
          protocols = ["tcp"];
          origin = "upstream";
        };
      };
      uid = {
        number = 3001;
        origin = "assigned";
        note = "Self-hosted photo/video management";
      };
    };
    initrd-ssh = {
      ports = {
        ssh = {
          number = 2222;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Initrd SSH used to unlock an encrypted host before the root filesystem exists (modules/nixos/_remote-unlock.nix)";
        };
      };
    };
    ipmi-exporter = {
      ports = {
        metrics = {
          number = 9290;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default; BMC hosts only";
        };
      };
    };
    ittools = {
      ports = {
        http = {
          number = 8901;
          protocols = ["tcp"];
          origin = "assigned";
          note = "Podman container";
        };
      };
    };
    jellyfin = {
      ports = {
        http = {
          number = 8096;
          protocols = ["tcp"];
          origin = "upstream";
        };
      };
      uid = {
        number = 146;
        origin = "upstream";
        note = "LinuxServer.io PUID convention via nixflix";
      };
    };
    jobscraper = {
      ports = {
        http = {
          number = 8902;
          protocols = ["tcp"];
          origin = "assigned";
          note = "Podman container";
        };
      };
    };
    karakeep = {
      ports = {
        http = {
          number = 8904;
          protocols = ["tcp"];
          origin = "assigned";
        };
        chromeDebugging = {
          number = 9222;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default";
        };
      };
      uid = {
        number = 3007;
        origin = "assigned";
        note = "Bookmark/read-later manager with AI summaries";
      };
    };
    lidarr = {
      ports = {
        http = {
          number = 8686;
          protocols = ["tcp"];
          origin = "upstream";
        };
      };
      uid = {
        number = 306;
        origin = "upstream";
        note = "LinuxServer.io PUID convention via nixflix";
      };
    };
    litellm = {
      ports = {
        http = {
          number = 8923;
          protocols = ["tcp"];
          origin = "assigned";
          note = "mentat; 127.0.0.1 only, behind Caddy (llm.<domain>)";
        };
      };
    };
    llama-cpp = {
      ports = {
        api = {
          number = 8921;
          protocols = ["tcp"];
          origin = "assigned";
          note = "heartbeat; 0.0.0.0, open on tailscale0 only, backend key required; uid 3022; model children on ephemeral loopback ports";
        };
      };
      uid = {
        number = 3022;
        origin = "assigned";
        note = "llama.cpp router (heartbeat)";
      };
    };
    loki = {
      ports = {
        http = {
          number = 3100;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Also serves /metrics";
        };
      };
      uid = {
        number = 3005;
        origin = "assigned";
        note = "Log aggregation with per-level retention";
      };
    };
    mailarchiver = {
      ports = {
        http = {
          number = 8913;
          protocols = ["tcp"];
          origin = "assigned";
        };
      };
      uid = {
        number = 3011;
        origin = "assigned";
        note = "Email archival with OAuth via Authentik";
      };
    };
    masoodahmed = {
      uid = {
        number = 1000;
        origin = "assigned";
        note = "Admin on every machine";
      };
    };
    matrix = {
      ports = {
        http = {
          number = 8008;
          protocols = ["tcp"];
          origin = "upstream";
          note = "HTTP listener";
        };
        metrics = {
          number = 9092;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Localhost; /_synapse/metrics";
        };
        mas = {
          number = 8910;
          protocols = ["tcp"];
          origin = "assigned";
        };
        masHealth = {
          number = 8911;
          protocols = ["tcp"];
          origin = "assigned";
        };
        rtcJwt = {
          number = 8912;
          protocols = ["tcp"];
          origin = "assigned";
        };
        livekit = {
          number = 7880;
          protocols = ["tcp"];
          origin = "upstream";
        };
        livekitTcp = {
          number = 7881;
          protocols = ["tcp"];
          origin = "upstream";
        };
        livekitRtc = {
          range = {
            from = 50100;
            to = 50200;
          };
          protocols = ["udp"];
          origin = "upstream";
          note = "50100–50200";
        };
      };
      uid = {
        number = 3010;
        origin = "assigned";
        note = "Matrix Synapse delegated authentication; the =matrix-authentication-service= user";
      };
    };
    mcp-grafana = {
      ports = {
        api = {
          number = 8927;
          protocols = ["tcp"];
          origin = "assigned";
          note = "mentat; 127.0.0.1 only; behind LiteLLM's MCP gateway, read-only (machines/mentat/_mcp.nix)";
        };
      };
    };
    mcp-homeassistant = {
      ports = {
        api = {
          number = 8929;
          protocols = ["tcp"];
          origin = "assigned";
          note = "mentat; 127.0.0.1 only; behind LiteLLM's MCP gateway as homeassistant (read-only) and homeassistant_admin (machines/mentat/_mcp.nix)";
        };
      };
    };
    mcp-nixos = {
      ports = {
        api = {
          number = 8928;
          protocols = ["tcp"];
          origin = "assigned";
          note = "mentat; 127.0.0.1 only; behind LiteLLM's MCP gateway, option and package lookup (machines/mentat/_mcp.nix)";
        };
      };
    };
    mcp-searxng = {
      ports = {
        api = {
          number = 8931;
          protocols = ["tcp"];
          origin = "assigned";
          note = "mentat; 127.0.0.1 only; behind LiteLLM's MCP gateway, web search and URL reading (machines/mentat/_mcp.nix)";
        };
      };
    };
    media = {
      gid = {
        number = 169;
        origin = "upstream";
        note = "Shared group every media-touching service joins for library directory access.";
      };
    };
    meilisearch = {
      ports = {
        api = {
          number = 7700;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Karakeep search backend";
        };
      };
    };
    minecraft = {
      ports = {
        velocity = {
          number = 25565;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Public proxy on heartbeat";
        };
        forever = {
          number = 25567;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Localhost only, Fabric 1.20.1";
        };
      };
      uid = {
        number = 3014;
        origin = "assigned";
        note = "Minecraft servers and Velocity proxy";
      };
    };
    model-router = {
      ports = {
        api = {
          number = 8922;
          protocols = ["tcp"];
          origin = "assigned";
          note = "ixian; 0.0.0.0, open on tailscale0 only, backend key required; restarts strata.service via polkit";
        };
      };
      uid = {
        number = 3020;
        origin = "assigned";
        note = "Strata model-switching proxy (ixian)";
      };
    };
    mongodb = {
      ports = {
        mongodb = {
          number = 27017;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Localhost only (Nightscout)";
        };
      };
      uid = {
        number = 3012;
        origin = "assigned";
        note = "Document database (Nightscout backend)";
      };
    };
    mongodb-exporter = {
      ports = {
        metrics = {
          number = 9216;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default";
        };
      };
    };
    n8n = {
      ports = {
        http = {
          number = 5678;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default";
        };
        taskBroker = {
          number = 5679;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Localhost only; the Code node task runner connects to it";
        };
      };
      uid = {
        number = 3026;
        origin = "assigned";
        note = "Workflow automation (heartbeat)";
      };
    };
    navidrome = {
      ports = {
        http = {
          number = 4533;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Music server; reads Lidarr's music library";
        };
      };
    };
    nfs = {
      ports = {
        nfs = {
          number = 2049;
          protocols = ["tcp"];
          origin = "upstream";
          note = "NFSv4 server on heartbeat";
        };
      };
    };
    nightscout = {
      ports = {
        http = {
          number = 8914;
          protocols = ["tcp"];
          origin = "assigned";
        };
      };
      uid = {
        number = 3013;
        origin = "assigned";
        note = "CGM dashboard for diabetes management";
      };
    };
    node-exporter = {
      ports = {
        metrics = {
          number = 9100;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Reserved, nothing binds it: Alloy collects node metrics with its own `prometheus.exporter.unix` component, which serves no HTTP endpoint, and no host enables nixpkgs' node exporter. The row is the number a future node exporter must take";
        };
      };
    };
    opencloud = {
      ports = {
        http = {
          number = 8905;
          protocols = ["tcp"];
          origin = "assigned";
          note = "Podman container";
        };
        collabora = {
          number = 8906;
          protocols = ["tcp"];
          origin = "assigned";
          note = "Podman container (internal 9980)";
        };
        wopi = {
          number = 8907;
          protocols = ["tcp"];
          origin = "assigned";
          note = "Retired: OpenCloud WOPI container, folded into the server container 2026-12-08; do not reuse";
        };
        metrics = {
          number = 8908;
          protocols = ["tcp"];
          origin = "assigned";
        };
      };
      uid = {
        number = 3008;
        origin = "assigned";
        note = "File sync & share (ownCloud successor)";
      };
    };
    open-webui = {
      ports = {
        http = {
          number = 8924;
          protocols = ["tcp"];
          origin = "assigned";
          note = "heartbeat; loopback behind Caddy (llmchat.<domain>)";
        };
      };
      uid = {
        number = 3023;
        origin = "assigned";
        note = "Open WebUI chat front end (heartbeat)";
      };
    };
    postgres-exporter = {
      ports = {
        metrics = {
          number = 9187;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default";
        };
      };
    };
    postgresql = {
      ports = {
        postgresql = {
          number = 5432;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default, localhost only";
        };
      };
    };
    prometheus = {
      ports = {
        http = {
          number = 9090;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default. Also serves /metrics";
        };
      };
    };
    prowlarr = {
      ports = {
        http = {
          number = 9696;
          protocols = ["tcp"];
          origin = "upstream";
        };
      };
      uid = {
        number = 293;
        origin = "upstream";
        note = "LinuxServer.io PUID convention via nixflix";
      };
      gid = {
        number = 287;
        origin = "upstream";
        note = "LinuxServer.io PUID convention via nixflix";
      };
    };
    qbittorrent = {
      ports = {
        http = {
          number = 8282;
          protocols = ["tcp"];
          origin = "upstream";
          note = "nixflix default; WebUI in the WireGuard netns, host DNATs to it; Authentik outpost in front. UID is dynamic (990 on heartbeat): nixflix means to pin 70 but its `mkForce {...} // {uid}` drops it";
        };
      };
    };
    questarr = {
      ports = {
        http = {
          number = 8925;
          protocols = ["tcp"];
          origin = "assigned";
          note = "heartbeat; Podman, host network, loopback behind Caddy (questarr.<domain>)";
        };
      };
      uid = {
        number = 3024;
        origin = "assigned";
        note = "Video game manager (heartbeat, Podman)";
      };
    };
    radarr = {
      ports = {
        http = {
          number = 7878;
          protocols = ["tcp"];
          origin = "upstream";
        };
      };
      uid = {
        number = 275;
        origin = "upstream";
        note = "LinuxServer.io PUID convention via nixflix";
      };
    };
    recyclarr = {
      uid = {
        number = 269;
        origin = "upstream";
        note = "LinuxServer.io PUID convention via nixflix. Recyclarr has no listening port (nixflix runs it as a scheduled sync, not a service).";
      };
    };
    rpc = {
      uid = {
        number = 271;
        origin = "upstream";
        note = "NixOS's rpcbind user, which comes with the NFS server";
      };
    };
    sabnzbd = {
      ports = {
        http = {
          number = 8080;
          protocols = ["tcp"];
          origin = "upstream";
        };
      };
      uid = {
        number = 38;
        origin = "upstream";
        note = "LinuxServer.io PUID convention via nixflix";
      };
    };
    searx = {
      ports = {
        metasearch = {
          number = 8918;
          protocols = ["tcp"];
          origin = "assigned";
          note = "Retired: SearXNG metasearch, removed 2026-11-17; do not reuse";
        };
      };
      uid = {
        number = 3018;
        origin = "assigned";
        note = "Retired: SearXNG metasearch, removed 2026-11-17; do not reuse";
      };
    };
    searxng = {
      ports = {
        http = {
          number = 8930;
          protocols = ["tcp"];
          origin = "assigned";
          note = "heartbeat; 127.0.0.1 only; behind Caddy, served to the server and home VLANs and the tailnet only (modules/services/searxng)";
        };
      };
    };
    seerr = {
      ports = {
        http = {
          number = 5055;
          protocols = ["tcp"];
          origin = "upstream";
          note = "=homelab.services.arr.seerr= — https://seerr.dev, media request/discovery manager";
        };
      };
      uid = {
        number = 262;
        origin = "upstream";
        note = "LinuxServer.io PUID convention via nixflix";
      };
      gid = {
        number = 250;
        origin = "upstream";
        note = "LinuxServer.io PUID convention via nixflix";
      };
    };
    slskd = {
      ports = {
        http = {
          number = 5030;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Soulseek web interface; upstream default";
        };
        soulseek = {
          number = 50300;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Soulseek peer listener on heartbeat; opened in the firewall and DNAT'd into the WireGuard netns";
        };
      };
    };
    smartctl-exporter = {
      ports = {
        metrics = {
          number = 9633;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default; physical hosts";
        };
      };
    };
    sonarr = {
      ports = {
        http = {
          number = 8989;
          protocols = ["tcp"];
          origin = "upstream";
        };
      };
      uid = {
        number = 274;
        origin = "upstream";
        note = "LinuxServer.io PUID convention via nixflix";
      };
    };
    ssh = {
      ports = {
        ssh = {
          number = 22222;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Non-standard port, key-only auth";
        };
      };
    };
    steam = {
      ports = {
        streaming = {
          range = {
            from = 27031;
            to = 27035;
          };
          protocols = ["udp"];
          origin = "upstream";
          note = "Steam Remote Play on the desktops";
        };
        remotePlay = {
          number = 27036;
          protocols = ["tcp" "udp"];
          origin = "upstream";
          note = "Steam Remote Play and peer discovery on the desktops";
        };
        remotePlayControl = {
          number = 27037;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Steam Remote Play on the desktops";
        };
        gameTransfers = {
          number = 27040;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Steam local network game transfers on the desktops";
        };
        remotePlayVr = {
          number = 10400;
          protocols = ["udp"];
          origin = "upstream";
          note = "Steam Remote Play on the desktops";
        };
        remotePlayVrAlt = {
          number = 10401;
          protocols = ["udp"];
          origin = "upstream";
          note = "Steam Remote Play on the desktops";
        };
      };
    };
    strata = {
      ports = {
        http = {
          number = 8916;
          protocols = ["tcp"];
          origin = "assigned";
          note = "Localhost only (ixian); SSH tunnel";
        };
      };
      uid = {
        number = 3016;
        origin = "assigned";
        note = "Local LLM inference server (ixian)";
      };
    };
    tailscale = {
      ports = {
        peerRelay = {
          number = 8932;
          protocols = ["udp"];
          origin = "assigned";
          note = "commrelay; carries CI's connections to guild";
        };
        wireguard = {
          number = 41641;
          protocols = ["udp"];
          origin = "upstream";
          note = "Tailscale hosts, except those that pick a random port (randomPort)";
        };
      };
    };
    uptime-kuma = {
      ports = {
        http = {
          number = 3001;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default";
        };
      };
      uid = {
        number = 3002;
        origin = "assigned";
        note = "Service health monitoring and status pages";
      };
    };
    vaultwarden = {
      ports = {
        http = {
          number = 8222;
          protocols = ["tcp"];
          origin = "upstream";
        };
      };
      uid = {
        number = 3003;
        origin = "assigned";
        note = "Bitwarden-compatible password manager";
      };
    };
    voyageonwheels = {
      uid = {
        number = 1002;
        origin = "assigned";
        note = "Console account on =ixian= (autologin into Steam Gaming Mode; no sudo, no SSH)";
      };
    };
    wake-proxy = {
      ports = {
        api = {
          number = 8926;
          protocols = ["tcp"];
          origin = "assigned";
          note = "mentat; 127.0.0.1 only; LiteLLM -> model-router, wakes ixian (machines/mentat/_wol.nix)";
        };
      };
    };
    zainahmed = {
      uid = {
        number = 1001;
        origin = "assigned";
        note = "Desktop-only user on =sonic= (no sudo, no SSH)";
      };
    };
    zfs-exporter = {
      ports = {
        metrics = {
          number = 9134;
          protocols = ["tcp"];
          origin = "upstream";
          note = "Upstream default";
        };
      };
    };
  };

  exceptions = {
    port-8080 = {
      kind = "collision";
      space = "ports";
      number = 8080;
      identities = ["headscale" "sabnzbd"];
      reason = "Both are on 8080, on different hosts. Headscale's move to its reserved 8917 is separate work.";
      tracking = "https://github.com/masood09/nix/issues/208";
    };
    port-5353 = {
      kind = "collision";
      space = "ports";
      number = 5353;
      identities = ["avahi" "home-assistant"];
      reason = "mDNS has one well-known port. Avahi (usul) and Home Assistant (heartbeat) each use it, on different hosts.";
      tracking = "https://github.com/masood09/nix/issues/151";
    };
    qbittorrent-uid = {
      kind = "droppedPin";
      identity = "qbittorrent";
      intended = 70;
      observed = {
        heartbeat = 990;
      };
      reason = "nixflix's mkForce drops the pin, so heartbeat took 990 from the Dynamic range. Restic does not back up the uid-map: after a rebuild from backup, pin the user to 990 or chown its files to the UID it gets.";
      tracking = "https://github.com/masood09/nix/issues/161";
    };
    slskd-uid = {
      kind = "droppedPin";
      identity = "slskd";
      intended = 253;
      observed = {
        heartbeat = 991;
      };
      reason = "nixflix's mkForce drops the pin, so heartbeat took 991 from the Dynamic range. Restic does not back up the uid-map: after a rebuild from backup, pin the user to 991 or chown its files to the UID it gets.";
      tracking = "https://github.com/masood09/nix/issues/161";
    };
    navidrome-uid = {
      kind = "droppedPin";
      identity = "navidrome";
      intended = 282;
      observed = {
        heartbeat = 992;
      };
      reason = "nixflix's mkForce drops the pin, so heartbeat took 992 from the Dynamic range. Restic does not back up the uid-map: after a rebuild from backup, pin the user to 992 or chown its files to the UID it gets.";
      tracking = "https://github.com/masood09/nix/issues/161";
    };
  };
}
