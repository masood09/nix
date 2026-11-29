# The registry allocates service facts, not host identity

The registry table owns ports, service IDs and domain prefixes. It deliberately
does not own host identity: LAN and tailnet addresses, VLAN membership, the
headscale DNS record blob, and anything else that describes a machine rather
than a service. Those stay derived in the machine file that needs them, so
`machines/mentat/_mcp.nix` still reads heartbeat's Grafana, Home Assistant and
SearXNG URLs out of the evaluated flake, and `programs.litellm-mcp.host` is
still a hostname string in each client's config.

## Considered Options

- One table covering services and hosts. Rejected for now: host identity is a
  larger question with its own arguments (DNS as data, tailscale facts leaking
  into machine files, per-client hostname strings), and folding it into the
  registry commit would have buried the service-side change it was discovered
  during.
- Machine-local copies of service facts, so no host reads another host.
  Rejected: it reintroduces exactly the drift the registry exists to remove.
- Fleet-wide uniqueness by evaluating every host from inside another host's
  config. Rejected outright: it cycles the evaluation.

## Consequences

Uniqueness is proven inside the table and in snapshots, not by observing the
fleet, so a collision with another host's allocation is visible only in the
generated document. Cross-host coupling stays visible in machine files, which is
the seed of a later fleet-catalog decision rather than an oversight.

Status: accepted 2026-11-29, implementation pending.
