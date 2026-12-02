# Immich sub-module — Alloy scrape of Immich's OpenTelemetry Prometheus metrics.
# Two endpoints on the immich-server process: the API server (request rates,
# response times) and the microservices/job runners (queue depth, job durations,
# image/video processing). Both numbers are identity immich's `metrics` and
# `microservicesMetrics` ports in the Registry, which is also what default.nix
# sets the listeners to. A `component` label distinguishes the two on
# otherwise-identical metric names.
{
  config,
  lib,
  ...
}: let
  alloyEnabled = config.homelab.services.alloy.enable;
  immichCfg = config.homelab.services.immich;

  registry = import ../../../lib/registry-option.nix {inherit lib;};
  ports = (registry.forIdentity "immich").entry.ports;
in {
  config = {
    environment.etc."alloy/immich.alloy" = lib.mkIf (immichCfg.enable && alloyEnabled) {
      text = ''
        prometheus.scrape "immich_target" {
          targets = [
            {
              __address__ = "127.0.0.1:${toString ports.metrics.number}",
              instance    = sys.env("ALLOY_HOSTNAME"),
              component   = "api",
            },
            {
              __address__ = "127.0.0.1:${toString ports.microservicesMetrics.number}",
              instance    = sys.env("ALLOY_HOSTNAME"),
              component   = "microservices",
            },
          ]

          forward_to = [prometheus.remote_write.metrics_service.receiver]
        }
      '';
    };
  };
}
