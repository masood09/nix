# The fleet's allocation table.
#
# Every port, service id and subdomain that this repo's own modules choose is
# written here once, and each option default reads its slot. Two hosts cannot
# end up on the same number because the number is written once, not because a
# check noticed: one host's evaluation cannot see another host's config, so a
# fleet-wide "ask every host for its ports and complain on a collision" check is
# not evaluable in this repo. (docs/adr/0001)
#
# Shape. The registry root stands where `homelab` stands, so a slot sits at the
# same nesting as the service it belongs to. A slot is named for the *role* the
# number plays (listen, metrics, admin, rpc, web) rather than for the option that
# consumes it, which keeps every read the same shape:
#
#     homelab.services.actual.listenPort      <- services.actual.listen.port
#     homelab.services.garage.admin.port      <- services.garage.admin.port
#     homelab.services.opencloud.collabora.port <- services.opencloud.collabora.listen.port
#
# The leaf record carries the number beside the note that says what it is for,
# so the reason travels with the number instead of living in a separate document.
#
# A machine may still override a slot when a host genuinely needs a different
# number; the assertion module in modules/shared/options.nix rejects a number
# that collides with any other allocation in this table.
#
# Not allocated here, deliberately:
#   - Which machine runs what. Host identity is a separate problem and is not a
#     number. (docs/adr/0005)
#   - Another service's name or address. A service that points at a peer still
#     composes that name locally until the fleet catalog exists.
#   - Ports inside a container network (OpenCloud's 9200, 9205, 9233, 9300 and
#     9301, Collabora's 9980). Only the host-visible publish slot is an
#     allocation.
#
# `managedBy` on a claim says who chooses the number: "upstream" (an upstream
# NixOS module's default that we keep) or "nixflix" (the arr media stack from the
# nixflix flake input). Rows without `managedBy` are this repo's own choices.
{
  # The next unallocated number in each block. Bump it when a row is added.
  next = {
    humanUid = 1003;
    serviceId = 3025;
    port = 8932;
  };

  humans = {
    masoodahmed = {
      uid = 1000;
      note = "Admin on every machine.";
    };
    zainahmed = {
      uid = 1001;
      note = "Desktop-only user on sonic (no sudo, no SSH).";
    };
    voyageonwheels = {
      uid = 1002;
      note = "Console account on ixian (autologin into Steam Gaming Mode; no sudo, no SSH).";
    };
  };

  groups = {
    media = {
      gid = 169;
      managedBy = "nixflix";
      note = "Shared group every media-touching service joins for library directory access.";
    };
  };

  boot = {
    ssh = {
      listen = {
        port = 2222;
        note = "Initrd SSH used to unlock a LUKS host before the root filesystem exists.";
      };
    };
  };

  mcp = {
    note = ''
      The MCP gateway's servers (mentat). Each one listens on loopback only and
      is reached through the LiteLLM gateway's MCP endpoint, never directly
      (docs/adr/0003). They carry no id: every one runs with DynamicUser.
    '';
    grafana = {
      listen = {
        port = 8927;
        note = "127.0.0.1 only; read-only Grafana endpoint.";
      };
    };
    nixos = {
      listen = {
        port = 8928;
        note = "127.0.0.1 only; NixOS option and package lookup.";
      };
    };
    homeassistant = {
      listen = {
        port = 8929;
        note = ''
          127.0.0.1 only; one process behind two gateway endpoints,
          homeassistant (read-only) and homeassistant_admin.
        '';
      };
    };
    searxng = {
      listen = {
        port = 8931;
        note = "127.0.0.1 only; web search and URL reading.";
      };
    };
  };

  wakeProxy = {
    listen = {
      port = 8926;
      note = "127.0.0.1 only (machines/mentat/_wol.nix); wakes ixian for local models.";
    };
  };

  services = {
    actual = {
      id = 3019;
      subdomain = "budget";
      note = "Actual Budget personal finance (heartbeat).";
      listen = {
        port = 8919;
        note = "heartbeat; loopback behind Caddy.";
      };
    };

    alloy = {
      id = 3000;
      note = "Grafana telemetry agent (logs/metrics shipping); its 12345 listener is an upstream default, claimed below.";
    };

    arr = {
      # Authentik's embedded LDAP outpost. The port belongs to Authentik, not to
      # an arr service, and it is the non-standard 3389 rather than 389.
      ldap = {
        port = 3389;
        note = "Authentik LDAP outpost (3389, not the standard 389); Jellyfin authenticates through it.";
      };
    };

    authentik = {
      subdomain = "auth";
      note = "Single sign-on for the fleet (accesscontrolsystem). No id of its own: authentik-nix makes its users.";
      listen = {
        port = 9300;
        note = "127.0.0.1 only; server metrics port (the `metricsPort` option).";
      };
      workerHttp = {
        port = 9001;
        note = "127.0.0.1 only; worker HTTP. Since authentik 2026.8 the worker must not share the server's 9000/9300 pair, or it binds them first and the server loops on address-in-use.";
      };
      workerMetrics = {
        port = 9301;
        note = "127.0.0.1 only; worker metrics.";
      };
      https = {
        port = 9443;
        note = "127.0.0.1 only; the address Caddy proxies to. Authentik 2026.8 serves the app here and returns empty 200s on its plain-HTTP listener.";
      };
    };

    aurral = {
      id = 3015;
      subdomain = "aurral";
      note = "Music discovery and playlist manager (heartbeat).";
      listen = {
        port = 8915;
        note = "heartbeat; loopback behind Caddy.";
      };
    };

    babybuddy = {
      id = 3004;
      subdomain = "babybuddy";
      note = "Baby tracking app (Podman container).";
      listen = {
        port = 8903;
        note = "Podman container.";
      };
    };

    blocky = {
      subdomain = null;
      note = "DNS server for the fleet; its recursive upstream is unbound.";
      dns = {
        port = 53;
        note = "TCP + UDP (the `dnsListen` option).";
      };
      metrics = {
        listen = {
          port = 4000;
          note = "/metrics scrape target.";
        };
      };
      unbound = {
        id = 3009;
        note = "Recursive resolver upstream for Blocky.";
        listen = {
          port = 5335;
          note = "127.0.0.1 only.";
        };
      };
    };

    console-mode = {
      id = 3021;
      subdomain = null;
      note = "Gaming/inference mode controller (ixian).";
    };

    garage = {
      id = 3006;
      subdomain = "s3";
      note = "S3-compatible object storage.";
      s3 = {
        port = 3900;
        note = "S3 API.";
      };
      rpc = {
        port = 3901;
        note = "127.0.0.1 only; node RPC.";
      };
      admin = {
        port = 3903;
        note = "Admin UI and metrics.";
      };
    };

    grafana = {
      subdomain = "grafana";
      note = "Dashboards; the upstream package owns its 3000 listener.";
    };

    headscale = {
      subdomain = "headscale";
      note = "Headscale VPN control plane (meshcontrol); its HTTP listener is an upstream default, claimed below.";
      metrics = {
        port = 9091;
        note = "Metrics listener.";
      };
      headplane = {
        note = "Web UI in front of Headscale.";
        listen = {
          port = 8909;
          note = "Headplane.";
        };
      };
    };

    home-assistant = {
      subdomain = "home";
      note = "Home Assistant (heartbeat); Podman with host networking.";
      listen = {
        port = 8920;
        note = "heartbeat; loopback behind Caddy.";
      };
      mdns = {
        port = 5353;
        note = "UDP; heartbeat LAN interface only, opened by openFirewall.";
      };
      homekit = {
        port = 21063;
        note = "TCP; heartbeat LAN interface only, opened by openFirewall.";
      };
    };

    immich = {
      id = 3001;
      subdomain = "photos";
      note = "Photo and video management (heartbeat); its 2283 and 3003 listeners are upstream defaults, claimed below.";
      apiMetrics = {
        port = 8081;
        note = "127.0.0.1 only; IMMICH_API_METRICS_PORT, scraped by Alloy.";
      };
      microservicesMetrics = {
        port = 8082;
        note = "127.0.0.1 only; OTEL job metrics, scraped by Alloy.";
      };
    };

    ittools = {
      subdomain = "ittools";
      note = "IT inventory (Podman container).";
      listen = {
        port = 8901;
        note = "Podman container.";
      };
    };

    jobscraper = {
      subdomain = "jobscraper";
      note = "Job listing scraper (Podman container).";
      listen = {
        port = 8902;
        note = "Podman container.";
      };
    };

    karakeep = {
      id = 3007;
      subdomain = "keep";
      note = ''
        Bookmark and read-later manager (heartbeat). commrelay publishes the same
        label by proxying to heartbeat's listener, so the label is one allocation
        even though two hosts serve it. Its Meilisearch and Chrome backends are
        claimed under `claims.karakeep`.
      '';
      listen = {
        port = 8904;
        note = "Karakeep web app.";
      };
    };

    litellm = {
      subdomain = "llm";
      note = "Model gateway (mentat); the MCP gateway's loopback URLs point at it.";
      listen = {
        port = 8923;
        note = "127.0.0.1 only, behind Caddy (llm.<domain>).";
      };
    };

    llama-cpp = {
      id = 3022;
      subdomain = null;
      note = "llama.cpp router (heartbeat); model children use ephemeral loopback ports.";
      listen = {
        port = 8921;
        note = "0.0.0.0, open on tailscale0 only, backend key required.";
      };
    };

    loki = {
      id = 3005;
      subdomain = "loki";
      note = "Log aggregation with per-level retention.";
      listen = {
        port = 3100;
        note = "Loki HTTP listener.";
      };
    };

    mailarchiver = {
      id = 3011;
      subdomain = "mailarchiver";
      note = "Email archival with OAuth via Authentik.";
      listen = {
        port = 8913;
        note = "MailArchiver web app.";
      };
    };

    matrix = {
      subdomain = "chat";
      note = ''
        Matrix deployment. The root label is "chat"; Synapse's own host label
        composes locally under it, which is why Synapse answers on
        chat.chat.<domain> and is not a second allocation.
      '';
      rtc = {
        note = "Matrix RTC (LiveKit).";
        lkJwtService = {
          listen = {
            port = 8912;
            note = "JWT signing service for LiveKit.";
          };
        };
        livekit = {
          listen = {
            port = 7880;
            note = "LiveKit.";
          };
          tcp = {
            port = 7881;
            note = "LiveKit RTC over TCP.";
          };
          rtcRange = {
            start = {
              port = 50100;
              note = "LiveKit RTC UDP range, 50100-50200.";
            };
            end = {
              port = 50200;
              note = "LiveKit RTC UDP range, 50100-50200.";
            };
          };
        };
      };
      synapse = {
        subdomain = null;
        note = "Synapse; its host label is composed from the matrix root locally.";
        listen = {
          port = 8008;
          note = "Synapse HTTP listener.";
        };
        metrics = {
          port = 9092;
          note = "127.0.0.1 only; /_synapse/metrics.";
        };
        mas = {
          id = 3010;
          note = "Matrix Authentication Service, Synapse's delegated authentication.";
          web = {
            port = 8910;
            note = "MAS web.";
          };
          health = {
            port = 8911;
            note = "MAS health endpoint.";
          };
        };
      };
    };

    minecraft = {
      id = 3014;
      subdomain = "minecraft";
      note = "Minecraft servers and the Velocity proxy (heartbeat).";
      public = {
        port = 25565;
        note = "Velocity proxy, published on the heartbeat LAN interface.";
      };
      forever = {
        port = 25567;
        note = "127.0.0.1 only; Fabric 1.20.1 backend.";
      };
    };

    model-router = {
      id = 3020;
      subdomain = null;
      note = "Strata model-switching proxy (ixian).";
      listen = {
        port = 8922;
        note = "0.0.0.0, open on tailscale0 only, backend key required.";
      };
    };

    mongodb = {
      id = 3012;
      subdomain = null;
      note = "Document database (Nightscout backend); its 27017 listener is an upstream default, claimed below.";
    };

    nightscout = {
      id = 3013;
      subdomain = "nightscout";
      note = "CGM dashboard for diabetes management.";
      listen = {
        port = 8914;
        note = "Nightscout web app.";
      };
    };

    open-webui = {
      id = 3023;
      subdomain = "llmchat";
      note = "Chat front end for the LiteLLM gateway (heartbeat).";
      listen = {
        port = 8924;
        note = "heartbeat; loopback behind Caddy (llmchat.<domain>).";
      };
    };

    opencloud = {
      id = 3008;
      subdomain = "cloud";
      note = "File sync and share (ownCloud successor). Container-internal ports (9200, 9205, 9233, 9300, 9301 and Collabora's 9980) are not fleet allocations.";
      listen = {
        port = 8905;
        note = "OpenCloud HTTP.";
      };
      collabora = {
        listen = {
          port = 8906;
          note = "Collabora Online editor; container-internal 9980.";
        };
      };
      wopi = {
        listen = {
          port = 8907;
          note = "WOPI server.";
        };
      };
      metrics = {
        listen = {
          port = 8908;
          note = "OpenCloud metrics.";
        };
      };
    };

    prometheus = {
      subdomain = "prometheus";
      note = "Metrics database; the upstream package owns its 9090 listener.";
    };

    questarr = {
      id = 3024;
      subdomain = "questarr";
      note = "Video game manager (heartbeat, Podman with host networking).";
      listen = {
        port = 8925;
        note = "heartbeat; loopback behind Caddy (questarr.<domain>).";
      };
    };

    searxng = {
      subdomain = "search";
      note = "Metasearch (heartbeat).";
      listen = {
        port = 8930;
        note = "127.0.0.1 only, behind Caddy; served to the server and home VLANs and the tailnet only.";
      };
    };

    ssh = {
      listen = {
        port = 22222;
        note = "Fleet SSH. Non-standard port, key-only auth.";
      };
    };

    strata = {
      id = 3016;
      subdomain = null;
      note = "Local LLM inference server (ixian); no domain, reached over an SSH tunnel.";
      listen = {
        port = 8916;
        note = "127.0.0.1 only (ixian); reached through an SSH tunnel.";
      };
    };

    uptime-kuma = {
      id = 3002;
      subdomain = "uptime";
      note = "Service health monitoring and status pages; upstream owns its 3001 listener.";
    };

    vaultwarden = {
      id = 3003;
      subdomain = "passwords";
      note = "Bitwarden-compatible password manager.";
      listen = {
        port = 8222;
        note = "Vaultwarden HTTP listener.";
      };
    };
  };

  # Numbers the fleet uses that this table does not choose: an upstream module's
  # default, or a well-known infrastructure port. A homelab allocation may not
  # take one of these, which is what keeps 8080 Sabnzbd's and not something else.
  claims = {
    alloy.http = {
      port = 12345;
      managedBy = "upstream";
      note = "Alloy's HTTP listener and /metrics scrape target.";
    };
    authentik.http = {
      port = 9000;
      managedBy = "upstream";
      note = ''
        Authentik's plain-HTTP server listener. It is set in the sops-backed
        authentik/.env file rather than in this repo, and since 2026.8 it serves
        empty 200s; Caddy proxies 9443 instead.
      '';
    };
    caddy = {
      http = {
        port = 80;
        managedBy = "upstream";
        note = "Redirects to HTTPS.";
      };
      https = {
        port = 443;
        managedBy = "upstream";
        note = "Reverse proxy for all service vhosts.";
      };
      admin = {
        port = 2019;
        managedBy = "upstream";
        note = "127.0.0.1 only; /metrics scrape target.";
      };
    };
    grafana.web = {
      port = 3000;
      managedBy = "upstream";
      note = "Grafana's own listener.";
    };
    headscale.http = {
      port = 8080;
      managedBy = "upstream";
      note = "Headscale HTTP; still the upstream default, reserved for 8917 (see reservations).";
    };
    immich = {
      web = {
        port = 2283;
        managedBy = "upstream";
        note = "Immich server.";
      };
      machineLearning = {
        port = 3003;
        managedBy = "upstream";
        note = "Immich machine learning service.";
      };
    };
    karakeep = {
      meilisearch = {
        port = 7700;
        managedBy = "upstream";
        note = "Karakeep search backend.";
      };
      chrome = {
        port = 9222;
        managedBy = "upstream";
        note = "Chrome remote debugging for Karakeep's archive worker.";
      };
    };
    mongodb.listen = {
      port = 27017;
      managedBy = "upstream";
      note = "127.0.0.1 only (Nightscout backend).";
    };
    postgresql.listen = {
      port = 5432;
      managedBy = "upstream";
      note = "127.0.0.1 only.";
    };
    prometheus.listen = {
      port = 9090;
      managedBy = "upstream";
      note = "Prometheus.";
    };
    uptime-kuma.listen = {
      port = 3001;
      managedBy = "upstream";
      note = "Uptime Kuma.";
    };
    exporters = {
      blackbox = {
        port = 9115;
        managedBy = "upstream";
        note = "watchfulsystem only.";
      };
      ipmi = {
        port = 9290;
        managedBy = "upstream";
        note = "BMC hosts only.";
      };
      mongodb = {
        port = 9216;
        managedBy = "upstream";
        note = "Nightscout backend metrics.";
      };
      node = {
        port = 9100;
        managedBy = "upstream";
        note = "Scraped through Alloy.";
      };
      postgres = {
        port = 9187;
        managedBy = "upstream";
        note = "PostgreSQL metrics.";
      };
      smartctl = {
        port = 9633;
        managedBy = "upstream";
        note = "Physical hosts only.";
      };
      zfs = {
        port = 9134;
        managedBy = "upstream";
        note = "ZFS hosts only.";
      };
    };
    # The arr media stack comes from the nixflix flake input, which chooses both
    # these ports and the vhost label in front of each one. They are claimed here
    # so a homelab service cannot be named `sonarr` or given port 8989 without the
    # table saying so. (docs/adr/0001)
    nixflix = {
      flareSolverr = {
        port = 8191;
        managedBy = "nixflix";
        note = "127.0.0.1 only; Prowlarr indexer proxy.";
      };
      jellyfin = {
        port = 8096;
        subdomain = "jellyfin";
        managedBy = "nixflix";
        note = "Media server (heartbeat).";
      };
      lidarr = {
        port = 8686;
        subdomain = "lidarr";
        managedBy = "nixflix";
        note = "Music library (heartbeat and accesscontrolsystem).";
      };
      navidrome = {
        port = 4533;
        subdomain = "navidrome";
        managedBy = "nixflix";
        note = "Music server (heartbeat); reads Lidarr's library.";
      };
      prowlarr = {
        port = 9696;
        subdomain = "prowlarr";
        managedBy = "nixflix";
        note = "Indexer manager (heartbeat and accesscontrolsystem).";
      };
      qbittorrent = {
        port = 8282;
        subdomain = "qbittorrent";
        managedBy = "nixflix";
        note = "WebUI in the WireGuard netns, host DNATs to it; Authentik outpost in front. nixflix means to pin uid 70 but its mkForce drops it, so the uid stays dynamic (990 on heartbeat).";
      };
      recyclarr = {
        port = null;
        managedBy = "nixflix";
        note = "No listening port: nixflix runs it as a scheduled sync, not a service.";
      };
      sabnzbd = {
        port = 8080;
        subdomain = "sabnzbd";
        managedBy = "nixflix";
        note = "Usenet downloader (heartbeat). Shares 8080 with Headscale (meshcontrol); the two are on different hosts today.";
      };
      seerr = {
        port = 5055;
        subdomain = "seerr";
        managedBy = "nixflix";
        note = "Media request and discovery manager (heartbeat).";
      };
      radarr = {
        port = 7878;
        subdomain = "radarr";
        managedBy = "nixflix";
        note = "Movie library (heartbeat and accesscontrolsystem).";
      };
      slskd = {
        port = 5030;
        subdomain = "slskd";
        managedBy = "nixflix";
        note = "Soulseek web interface (heartbeat and accesscontrolsystem).";
      };
      sonarr = {
        port = 8989;
        subdomain = "sonarr";
        managedBy = "nixflix";
        note = "TV library (heartbeat and accesscontrolsystem).";
      };
    };
  };

  # Held back, not yet in use.
  reservations = {
    headscaleHttp = {
      port = 8917;
      managedBy = "homelab";
      note = "Reserved for Headscale's HTTP listener (code-review finding 9); it is still on the upstream 8080.";
    };
  };
}
