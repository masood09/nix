# Homelab options — the binary cache (CI/CD to come) and a future Hermes agent
# host.
{config, ...}: {
  config = {
    homelab = {
      role = "server";
      purpose = "CI/CD & Binary Cache Server";

      guildCache = {
        enable = true;
      };
      isRootZFS = true;
      isEncryptedRoot = true;
      impermanence = true;

      networking = {
        hostName = "guild";
      };

      programs = {
        fastfetch = {
          zpools = [
            "rpool"
            "cipool"
            "agentpool"
          ];
        };
      };

      services = {
        # The wildcard certificate Caddy serves the cache with.
        acme = {
          zfs = {
            enable = true;
          };
        };

        # Ships journald logs to Loki and node metrics to Prometheus on
        # heartbeat via the shared alloy/.env endpoints.
        alloy = {
          enable = true;
        };

        # The fleet's binary cache.
        attic = {
          enable = true;
          environmentFile = config.sops.templates."attic.env".path;

          zfs = {
            enable = true;
          };
        };

        # Disabled: cached packages can be built again. Enable (with restic
        # secrets) once Hermes holds data worth keeping.
        backup = {
          enable = false;
        };

        caddy = {
          enable = true;
        };

        # Attic's database.
        postgresql = {
          enable = true;

          zfs = {
            enable = true;
            dataset = "cipool/ci/postgresql_17";
          };
        };

        # Bare-metal host with three SSDs: per-disk SMART health. No BMC, so
        # no IPMI exporter here.
        smartctl-exporter = {
          enable = true;
        };

        # ZFS root gets no impermanence bind-mounts: without its own
        # dataset the node key is lost at every boot and guild rejoins as
        # a new node with a new tailnet IP.
        tailscale = {
          enable = true;
          randomPort = true;

          zfs = {
            enable = true;
          };
        };
      };
    };

    security = {
      acme = {
        certs = {
          # As on mentat: the LAN redirects this VLAN's DNS traffic, so lego
          # can't check Cloudflare's nameservers from here. Wait a fixed time.
          ${config.networking.domain} = {
            extraLegoFlags = [
              "--dns.propagation.wait=60s"
            ];
          };
        };
      };
    };
  };
}
