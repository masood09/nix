# One Nix table allocates ports, service IDs and domain prefixes

`docs/service-registry.org` declared itself the single source of truth for
homelab ports, UIDs/GIDs and web domain prefixes, but it was prose: no
evaluation consulted it, so a module's option default could drift from it and
nothing noticed. Every port, service ID and subdomain belongs in one Nix
table exposed as `homelab.registry`, and a homelab-owned service's option
defaults read from it — a service is allocated in the table before it exists
as a module.

## Considered Options

- **Per-module literals plus a cross-host check.** Rejected: reading another
  host's evaluated config from inside a config cycles the eval, and every
  module's `listenPort` option exists with its default whether or not the
  service is enabled, so a naive comparison compares numbers that never reach
  the wire.
- **Prose only, as before.** Rejected: that is the state that allowed drift.

## Consequences

Uniqueness is guaranteed by construction (one allocation per row) rather than
detected. Ports have named slots because services like OpenCloud own four;
third-party-managed numbers (the nixflix arr stack's low UIDs, ports 53/80/443)
are carried as reserved rows with their owner named, so a new service cannot be
given one. The prose document keeps its commentary and policy text, with the
tables generated into marked regions and `just test` failing if they drift.

Status: accepted 2026-11-29, implementation pending.
