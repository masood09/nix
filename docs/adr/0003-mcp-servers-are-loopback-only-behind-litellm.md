# Agents reach MCP servers over loopback, through the LiteLLM gateway

Every other homelab service is published on a Caddy vhost behind Authentik SSO.
MCP servers deliberately are not: they bind to loopback on mentat and only the
LiteLLM gateway reaches them, so an agent talks to
`https://ai.mantannest.com/mcp/<servers>` with a LiteLLM virtual key. That is
the only path the agent-facing clients can actually authenticate — Pi, Claude
Code, Codex and opencode speak MCP over a plain HTTPS endpoint with a bearer
token, not through an SSO cookie flow — and the guardrails that matter are
inside the upstream servers (mcp-grafana's Loki and Prometheus guardrail modes,
mcp-searxng's refusal of loopback, private and link-local pages), not in a proxy
in front of them.

## Considered Options

- **A vhost per MCP server behind Authentik.** Rejected for now: mcp-grafana
  and ha-mcp have no support for authenticating against an IdP, so it would
  mean either putting a token-authenticated hole next to the SSO wall or
  standing up per-server auth of our own.
- **`mcp-remote` in front of each agent.** Rejected: it is not in nixpkgs —
  installation means npm tarballs or a vendored npm deps derivation — for no
  gain over `http://127.0.0.1:8927/mcp` when no_proxy already covers loopback.

## Consequences

Anything running on mentat can reach a process on its loopback. Accepted.
Inbound is not the only traffic though: every MCP server calls out to the system
it models — Grafana's and Home Assistant's vhosts, public NixOS documentation
sites, heartbeat's SearXNG — and only mcp-searxng carries a systemd network
restriction today, because its URL-reading tool is the one that would fetch an
internal page. That restriction pins SearXNG's hostname to heartbeat's address
on mentat's own VLAN, because MagicDNS would otherwise answer with a tailnet
address the rule blocks.

A per-server vhost is a real future change, not an oversight: it needs upstream
IdP support or a fleet-wide `mcp-remote` decision.

Status: accepted 2026-11-29, implementation pending.
