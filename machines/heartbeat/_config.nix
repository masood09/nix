# Homelab options — primary server (NAS + shared services on Dell R730xd).
{
  config,
  pkgs,
  ...
}: {
  config = {
    sops = {
      templates = {
        "navidrome-last-fm.env" = {
          content = ''
            ND_LASTFM_APIKEY=${config.sops.placeholder."aurral/last-fm/api-key"}
            ND_LASTFM_SECRET=${config.sops.placeholder."aurral/last-fm/api-secret"}
          '';
          owner = "navidrome";
          group = "media";
          mode = "0400";
          restartUnits = ["navidrome.service"];
        };

        "questarr.env" = {
          content = ''
            JWT_SECRET=${config.sops.placeholder."arr/questarr/jwt-secret"}
            CREDENTIALS_ENCRYPTION_KEY=${config.sops.placeholder."arr/questarr/credentials-encryption-key"}
            IGDB_CLIENT_ID=${config.sops.placeholder."arr/questarr/igdb-client-id"}
            IGDB_CLIENT_SECRET=${config.sops.placeholder."arr/questarr/igdb-client-secret"}
          '';
          mode = "0400";
          restartUnits = ["podman-questarr.service"];
        };
      };
    };

    homelab = {
      purpose = "Primary Homelab Core (NAS + Shared Services)";

      guildCache = {
        enable = true;
      };
      isRootZFS = true;
      isEncryptedRoot = true;
      impermanence = true;

      networking = {
        hostName = "heartbeat";
      };

      # NVIDIA Pascal GPU — NVENC/NVDEC for Jellyfin hardware transcoding.
      hardware = {
        graphics = {
          enable = true;
          driver = "nvidia";
          nvidia = {
            driverBranch = "legacy_580";
          };
        };
      };

      programs = {
        fastfetch = {
          zpools = [
            "rpool"
            "fpool"
            "dpool"
          ];
        };
      };

      services = {
        acme = {
          zfs = {
            enable = true;
          };
        };

        actual = {
          enable = true;

          oidc = {
            enable = true;
            # The Authentik app is bound to parents, which gates who gets an
            # account.
            userCreationMode = "login";
          };

          zfs = {
            enable = true;
            restic = {
              enable = true;
            };
          };
        };

        backup = {
          enable = true;

          serviceUnits = [
            "actual.service"
            "immich-machine-learning.service"
            "immich-server.service"
            "karakeep-browser.service"
            "karakeep-workers.service"
            "karakeep-web.service"
            "mailarchiver.service"
            "matrix-authentication-service.service"
            "matrix-synapse.service"
            "minecraft-server-forever.service"
            "minecraft-server-velocity.service"
            "nightscout.service"
            "open-webui.service"
            "podman-babybuddy.service"
            "podman-compose-opencloud-root.target"
            "podman-home-assistant.service"
            "vaultwarden.service"
          ];
        };

        arr = {
          enable = true;

          jellyfin = {
            enable = true;
            hardwareAccelerationType = "nvenc";

            ldap = {
              enable = true;
              server = "ldap.authentik.mantannest.com";
              baseDn = "dc=ldap,dc=mantannest,dc=com";
              bindDn = "cn=jellyfin-ldap-bind,ou=users,dc=ldap,dc=mantannest,dc=com";
              accessGroups = ["kids" "parents" "homelab-admins"];
              adminGroup = "homelab-admins";
            };
          };

          sonarr = {
            enable = true;
          };

          radarr = {
            enable = true;
          };

          lidarr = {
            enable = true;
          };

          navidrome = {
            enable = true;
          };

          slskd = {
            enable = true;
          };

          prowlarr = {
            enable = true;
          };

          flaresolverr = {
            enable = true;
          };

          sabnzbd = {
            enable = true;
          };

          qbittorrent = {
            enable = true;
          };

          recyclarr = {
            enable = true;
          };

          seerr = {
            enable = true;
          };

          # Frugal Usenet, per their own newsreader setup guide (billing.frugalusenet.com/page/newsreader):
          # primary server 50-75 connections recommended for optimal speeds (up to 100
          # allowed) on a fast line, EU server as ~30-connection insurance ("will likely
          # not provide much traffic"), bonus server separate system with a 1000GB/month
          # cap, lower priority.
          usenetProviders = [
            {
              name = "FrugalUsenet";
              host = "news.frugalusenet.com";
              port = 563;
              ssl = true;
              connections = 75;
              retention = 4000;
              priority = 0;
              username = {
                _secret = config.sops.secrets."arr/usenet/frugalusenet/username".path;
              };
              password = {
                _secret = config.sops.secrets."arr/usenet/frugalusenet/password".path;
              };
            }
            {
              name = "FrugalUsenet (EU backup)";
              host = "eunews.frugalusenet.com";
              port = 563;
              ssl = true;
              connections = 30;
              retention = 4000;
              priority = 1;
              backup = true;
              username = {
                _secret = config.sops.secrets."arr/usenet/frugalusenet/username".path;
              };
              password = {
                _secret = config.sops.secrets."arr/usenet/frugalusenet/password".path;
              };
            }
            {
              name = "FrugalUsenet (bonus)";
              host = "bonus.frugalusenet.com";
              port = 563;
              ssl = true;
              connections = 20;
              retention = 4000;
              priority = 2;
              backup = true;
              username = {
                _secret = config.sops.secrets."arr/usenet/frugalusenet/username".path;
              };
              password = {
                _secret = config.sops.secrets."arr/usenet/frugalusenet/password".path;
              };
            }
          ];

          indexers = [
            {
              name = "NZBgeek";
              apiKey = {
                _secret = config.sops.secrets."arr/indexers/nzbgeek/api-key".path;
              };
            }
            {
              name = "NzbPlanet";
              apiKey = {
                _secret = config.sops.secrets."arr/indexers/nzbplanet/api-key".path;
              };
            }
            {
              # Public tracker behind Cloudflare; the tag routes it through FlareSolverr.
              name = "1337x";
              tags = ["flaresolverr"];
            }
          ];
        };

        caddy = {
          enable = true;
        };

        dell-idrac-fan-controller = {
          enable = true;
        };

        # Hardware health for this bare-metal Supermicro box: per-disk SMART
        # (8× 14TB HDD + SSDs + NVMe) and local BMC sensors (temps, fans, PSU).
        smartctl-exporter = {
          enable = true;
        };

        ipmi-exporter = {
          enable = true;
          # The Supermicro BMC does not support DCMI power readings; keep the
          # other IPMI hardware and event-log collectors enabled.
        };

        grafana = {
          enable = true;

          discord = {
            enable = true;
          };

          zfs = {
            enable = true;
          };
        };

        aurral = {
          enable = true;

          # Stepping stone for the Aurral 2.x → 3 upgrade nixpkgs 26.11 ships:
          # 2.13 is the last 2.x line and runs the database migrations against
          # the live 2.10 library, which 3.x refuses to do itself. Deploy this
          # before the 26.11 bump, wait for the jobs to finish, then drop the
          # override so the package follows nixpkgs again.
          package = pkgs.aurral_213;

          oidc = {
            enable = true;
            adminUsers = ["me@ahmedmasood.com"];
          };
          zfs = {
            enable = true;
            restic = {
              enable = true;
            };
          };
        };

        home-assistant = {
          enable = true;

          # mDNS/HomeKit discovery on the LAN interface only.
          openFirewall = true;
          firewallInterfaces = ["enp1s0f1"];

          zfs = {
            enable = true;
            restic = {
              enable = true;
            };
          };
        };

        immich = {
          enable = true;

          zfs = {
            enable = true;
          };
        };

        ittools = {
          enable = true;
        };

        # Search page for home and the tailnet, and web search for AI agents
        # (the searxng MCP server on mentat). No login, so Caddy serves only
        # these networks: servers (mentat's MCP server), home, and the tailnet.
        searxng = {
          enable = true;
          environmentFile = config.sops.secrets."searxng/.env".path;
          allowedNetworks = [
            "10.0.20.0/24"
            "10.0.30.0/24"
            "100.64.0.0/10"
            "fd7a:115c:a1e0::/48"
          ];
        };

        jobscraper = {
          enable = true;
        };

        karakeep = {
          enable = true;
          openFirewall = true;

          zfs = {
            enable = true;
          };
        };

        # Reached by LiteLLM on mentat over the tailnet: the port is open on
        # tailscale0 only (the Headscale ACL limits it to mentat), and
        # requests need the shared backend key.
        llama-cpp = {
          enable = true;
          listenAddress = "0.0.0.0";
          apiKeyFile = config.sops.secrets."llm/backend-key".path;
          openFirewall = true;
          firewallInterfaces = ["tailscale0"];
        };

        loki = {
          enable = true;

          zfs = {
            enable = true;
          };
        };

        mailarchiver = {
          enable = true;

          zfs = {
            enable = true;
          };
        };

        matrix = {
          synapse = {
            enable = true;

            listenAddress = [
              "127.0.0.1"
              "100.64.0.21"
            ];

            zfs = {
              enable = true;
            };

            mas = {
              http = {
                trusted_proxies = [
                  "100.64.0.14"
                ];

                web = {
                  bindAddresses = [
                    "127.0.0.1"
                    "100.64.0.21"
                  ];
                };

                health = {
                  bindAddresses = [
                    "127.0.0.1"
                    "100.64.0.21"
                  ];
                };
              };
            };
          };
        };

        minecraft = {
          enable = true;
          openFirewall = true;

          zfs = {
            enable = true;
            dataset = "fpool/fast/services/minecraft";
          };
        };

        mongodb = {
          enable = true;

          zfs = {
            enable = true;
          };
        };

        nightscout = {
          enable = true;
          listenAddress = "127.0.0.1";
          openFirewall = false;
        };

        # Chat front end on llmchat.<domain>; models come from LiteLLM on
        # mentat, login from Authentik.
        open-webui = {
          enable = true;

          zfs = {
            enable = true;
            restic = {
              enable = true;
            };
          };

          # MCP tool connections through LiteLLM. Admins see all of them;
          # parentsGroup opens the rest to the parents group (its Open WebUI
          # ID, from the group Authentik's groups claim created).
          inference = {
            mcpConnections = let
              parentsGroup = "d26a7316-df0b-4946-8680-602a24cd467f";
            in {
              search = {
                name = "Search";
                description = "Web search and page reading (home SearXNG), and public GitHub repositories, read-only.";
                servers = ["searxng" "github"];
                groups = [parentsGroup];
              };
              homeassistant = {
                name = "Home Assistant";
                description = "Home Assistant, read-only: states, history, logs and automations.";
                servers = ["homeassistant"];
                groups = [parentsGroup];
              };
              homeassistant_admin = {
                name = "Home Assistant (admin)";
                description = "Home Assistant with write access: changes automations, scripts, dashboards and helpers.";
                servers = ["homeassistant_admin"];
              };
              development = {
                name = "Development";
                description = "NixOS, Home Manager and nix-darwin options and packages.";
                servers = ["nixos"];
                groups = [parentsGroup];
              };
              fleet = {
                name = "Fleet";
                description = "Homelab logs, metrics and alert rules from Grafana, read-only.";
                servers = ["grafana"];
              };
            };
          };
        };

        opencloud = {
          enable = true;

          zfs = {
            enable = true;
          };
        };

        podman = {
          enable = true;

          zfs = {
            enable = true;
          };
        };

        questarr = {
          enable = true;
          environmentFile = config.sops.templates."questarr.env".path;

          zfs = {
            enable = true;
            restic = {
              enable = true;
            };
          };
        };

        postgresql = {
          enable = true;
          enableTCPIP = true;

          zfs = {
            enable = true;
          };
        };

        prometheus = {
          enable = true;

          zfs = {
            enable = true;
          };
        };

        tailscale = {
          enable = true;
          randomPort = true;

          zfs = {
            enable = true;
          };
        };

        vaultwarden = {
          enable = true;

          zfs = {
            enable = true;
          };
        };
      };
    };

    nixflix = {
      vpn = {
        enable = true;
        wgConfFile = config.sops.secrets."arr/vpn/nord-wireguard-config".path;
        accessibleFrom = [
          "10.0.20.0/24"
        ];
      };

      navidrome = {
        users = {
          "Masood Ahmed" = {
            userName = "masood";
            isAdmin = true;
            password = {
              _secret = config.sops.secrets."arr/navidrome/admin-password".path;
            };
          };
        };
      };

      slskd = {
        enable = true;
        openFirewall = true;
        username = {
          _secret = config.sops.secrets."arr/slskd/web-username".path;
        };
        password = {
          _secret = config.sops.secrets."arr/slskd/web-password".path;
        };
        apiKey = {
          _secret = config.sops.secrets."arr/slskd/api-key".path;
        };

        settings = {
          # Authentik protects the public vhost. slskd's own JWT login cannot
          # consume Authentik's proxy session, so leaving it enabled makes the
          # UI load but causes every API request to return 401.
          web = {
            authentication = {
              disabled = true;
            };
          };

          shares = {
            directories = ["/mnt/tank/media/library/music"];
          };

          soulseek = {
            username = {
              _secret = config.sops.secrets."arr/slskd/soulseek-username".path;
            };
            password = {
              _secret = config.sops.secrets."arr/slskd/soulseek-password".path;
            };
          };
        };

        vpn.enable = true;
      };
    };

    services = {
      # NFS export of the Questarr game library for ixian (console-side
      # mount lives in machines/ixian; stage-and-unpack flow). Access
      # control is the export line itself: read-only, pinned to ixian's
      # LAN address, which is a DHCP lease — reserve it on the router or
      # update it here. NFSv4-only clients need TCP 2049 alone; rpcbind,
      # mountd, and statd traffic is v3-era and never crosses the LAN.
      nfs = {
        server = {
          enable = true;
          exports = ''
            /mnt/tank/media/library/games 10.0.30.5/32(ro,no_subtree_check)
          '';
        };
      };

      prometheus = {
        exporters = {
          ipmi = {
            configFile = pkgs.writeText "ipmi-exporter-heartbeat.yml" ''
              modules:
                default:
                  collectors:
                    - bmc
                    - ipmi
                    - chassis
                    - sel
                    - sel-events
            '';
          };
        };
      };
    };

    systemd = {
      services = {
        navidrome = {
          serviceConfig = {
            EnvironmentFile = [config.sops.templates."navidrome-last-fm.env".path];
          };
        };
      };
    };
  };
}
