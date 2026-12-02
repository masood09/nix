# Alloy's self-scrape, rendered rather than static so the scrape target names the
# Registry's `metrics` port for identity alloy instead of restating it as a
# literal. A static file under environment.etc cannot read the table.
{port}: ''
  // Alloy self-metrics — scrape the agent's own /metrics endpoint so every host
  // emits a heartbeat series (alloy_build_info, component health, WAL/remote-write
  // queue depth). Because the fleet uses remote_write (push), Prometheus has no
  // per-host scrape target and therefore no `up` series; this self-scrape is the
  // only per-host liveness signal, and the foundation for a future staleness /
  // dead-agent alert. The port is the Registry's `metrics` port for identity
  // alloy, where Alloy's HTTP server listens when the module leaves it at the
  // upstream default (`lib/registry.nix`).
  prometheus.scrape "alloy_self" {
  	targets = [
  		{
  			__address__ = "127.0.0.1:${toString port}",
  			instance    = sys.env("ALLOY_HOSTNAME"),
  		},
  	]

  	forward_to = [prometheus.remote_write.metrics_service.receiver]
  }
''
