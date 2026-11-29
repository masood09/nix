# The MCP gateway owns its servers; LiteLLM consumes only the catalog

Four MCP servers, their LiteLLM catalog entries, the hardening baseline shared
between them, the bundle groups and the bundle-name assertions filled 399 lines
of `machines/mentat/_mcp.nix`. They belong in one module,
`modules/services/mcp-gateway`, which owns the units, the loopback ports, the
hardening baseline and the egress rules, and publishes a **catalog** into
`homelab.services.litellm.mcpServers`. LiteLLM does not know the units exist,
and client modules read the gateway's published **bundles** rather than
LiteLLM's catalog.

## Considered Options

- **One module per MCP server.** Rejected: the hardening baseline and the unit
  shape are already shared in that one file, and splitting them per server puts
  the shared policy where nothing can keep it shared.
- **LiteLLM owns the servers.** Rejected: LiteLLM cannot own a unit's
  `NoNewPrivileges`, and the fleet would then configure MCP processes in the
  module of the thing that merely forwards them.

## Consequences

One **server** can answer two ways — ha-mcp declares a read-only **endpoint**
and a writable one under the same process — so the unit name and the catalog
entry name are no longer the same thing. Unit names stay machine-visible
because `machines/mentat/_secrets.nix` restarts `mcp-grafana.service` and
`mcp-homeassistant.service` when their tokens rotate.

Moving the **Egress rule** of each server is part of this move; changing what
those rules say is not (ADR-0007).

Status: accepted 2026-11-29, implementation pending.
