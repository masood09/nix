# Homelab options — monitoring server (Uptime Kuma).
let
  table = import ../../lib/registry.nix;
in {
  config = {
    homelab = {
      purpose = "Monitoring & Service Health (Uptime Kuma)";

      guildCache = {
        enable = true;
      };
      isRootZFS = true;
      isEncryptedRoot = true;
      impermanence = true;

      hardware = {
        isVM = true;
      };

      networking = {
        hostName = "watchfulsystem";
      };

      programs = {
        fastfetch = {
          zpools = ["rpool"];
        };
      };

      services = {
        acme = {
          zfs = {
            enable = true;
          };
        };

        backup = {
          enable = true;

          # No services are stopped. uptime-kuma keeps its SQLite database in
          # its dataDir, which is the uptime-kuma dataset — so one atomic
          # snapshot captures the db and its journal together, and SQLite
          # recovers on open exactly as it would after a power cut. Stopping it
          # only created a monitoring blind spot during the backup window.
          serviceUnits = [];
        };

        caddy = {
          enable = true;
        };

        # External black-box probing from the watcher host — reachability, HTTP
        # status, latency, and TLS cert expiry for the public vhosts, plus DNS
        # resolver health and raw TCP reachability for non-HTTP services (e.g.
        # the Minecraft proxy). Mirrors the endpoints tracked in uptime-kuma,
        # but feeds the central Prometheus so it can join dashboards and alerting.
        blackbox-exporter = {
          enable = true;

          httpTargets = [
            "https://auth.mantannest.com/-/health/live/"
            "https://budget.mantannest.com/health"
            "https://grafana.mantannest.com/api/health"
            "https://headscale.mantannest.com/health"
            "https://headscale.mantannest.com/admin/healthz"
            "https://photos.mantannest.com/api/server/ping"
            "https://ittools.mantannest.com"
            "https://jobscraper.mantannest.com/health"
            "https://keep.mantannest.com/api/health"
            "https://loki.mantannest.com/ready"
            "https://chat.mantannest.com/-/health"
            "https://mas.chat.mantannest.com/-/health"
            "https://llmchat.mantannest.com/health"
            "https://n8n.mantannest.com/healthz"
            "https://cloud.mantannest.com/-/health"
            "https://collabora.cloud.mantannest.com/hosting/discovery"
            "https://prometheus.mantannest.com/-/healthy"
            "https://passwords.mantannest.com"
          ];

          dnsTargets = [
            "100.64.0.17:53"
            "100.64.0.5:53"
          ];

          # Per-world forced-host name, not the bare minecraft.mantannest.com —
          # Velocity's forced-hosts map only recognizes forever., so that's
          # the actual player-facing address. Bare tcp_connect can't tell a
          # per-backend crash from a proxy crash (both hit the same Velocity
          # listener), but at least confirms the public proxy port is reachable,
          # which is identity minecraft's `velocity` entry in lib/registry.nix.
          tcpTargets = [
            "forever.minecraft.mantannest.com:${toString table.identities.minecraft.ports.velocity.number}"
          ];
        };

        tailscale = {
          enable = true;

          zfs = {
            enable = true;
          };
        };

        uptime-kuma = {
          enable = true;

          zfs = {
            enable = true;
          };
        };
      };
    };
  };
}
