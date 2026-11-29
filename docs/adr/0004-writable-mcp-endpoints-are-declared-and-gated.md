# A writable MCP endpoint is declared in Nix and gated per client

`homeassistant_admin` can create and change automations, scripts, dashboards
and helpers, and restore backups, acting as a single admin Home Assistant user.
Today the only record of that is a description string, and the access decision
is made by hand in LiteLLM's admin UI, which no evaluation can see. Every MCP
endpoint declares whether it is read-only, and a client's Home Manager module
refuses to wire a bundle that contains a writable endpoint unless that client
names it explicitly.

## Considered Options

- Leave it in prose and admin-UI grants. Rejected: the fleet's access model is
  "per client, revocable in one place", and a grant made in a web UI is neither
  reviewable in a diff nor visible to the module assembling a client's access.
- Assert on the gateway side that a writable endpoint may never appear in a
  derived bundle. Rejected: it contradicts deriving one bundle per server, and
  the admin endpoint exists precisely to be reachable.

## Consequences

Nix records the intent and blocks accidental widening, but the actual
enforcement is still LiteLLM's virtual-key grants plus the upstream server's own
flags. A grant made in the UI can diverge from what Nix believes; the assertion
catches the config half of that, not the UI half.

Status: accepted 2026-11-29, implementation pending.
