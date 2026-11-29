# The gateway move preserves each server's egress rules

The move into `modules/services/mcp-gateway` keeps every **MCP server**'s
**Egress rule** exactly as it is today, which means three of the four carry
none. The deny-all-private-networks default, with each server's allow-list
derived from the host it already points at, is the destination — and it is a
separate change with its own commit.

## Considered Options

- **Apply the deny-all baseline while moving.** Rejected: today only
  mcp-searxng restricts its addresses, so a module default of "deny private
  networks unless named" would silently add restrictions to mcp-grafana,
  mcp-nixos and mcp-homeassistant — and break the first and third, which reach
  heartbeat through its web domain and would need a named allow and a hostname
  pin like the one SearXNG already carries. A move is checkable because nothing
  is meant to change; mixing a tightening into it destroys that check.
- **Leave the deny-all default out entirely.** Rejected: it is the point of
  owning the servers. mcp-searxng needed a hand-written private-network list
  because it fetches arbitrary URLs; the next server that fetches something
  should get that protection without anyone remembering to write it.

## Consequences

The refactor is provable by snapshot diff because it promises no behaviour
change (ADR-0006). The hardening change lands after it, on top of a snapshot
that already passes, and is reviewed as the security change it is — including
which hostname pins it needs, because an allow-list only works against the
address a name actually resolves to.

Status: accepted 2026-11-29, implementation pending.
