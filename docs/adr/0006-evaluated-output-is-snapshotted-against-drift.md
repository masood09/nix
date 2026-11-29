# Evaluated output is the test surface, snapshotted against drift

There is no unit-test suite and no CI gate: validation is `just test`, run
locally. On top of that, two snapshots belong in the repo and are compared
during `just test` — what the MCP gateway derives for LiteLLM and for client
modules, and every host's registry-derived ports and service IDs. A mistyped
registry row or a lost MCP bundle then fails as a diff instead of surfacing as a
broken agent.

## Considered Options

- Snapshot the systemd units as well. Rejected: `ExecStart` embeds a nix store
  path, so every mcp-grafana or ha-mcp upgrade would fail the check until the
  snapshot was re-blessed — a check that fails for package upgrades gets
  disabled rather than updated.
- A flake `checks.` output or a CI job. Rejected for now: no CI workflow here
  runs `just test`, and `nix flake check` builds derivations nobody needs for a
  config-only change.
- No snapshots at all. Rejected: the refactor moves facts between modules, and
  a move is exactly the change where a silent difference is easiest to make.

## Consequences

Snapshots compare what consumers see, not how a unit is built, so they stay
green across version bumps by design. Regenerating one is a deliberate act
(`just golden`) and its diff is the review. Because CI does not run these
checks, they only fail on a machine where someone remembered to run `just test`.

Status: accepted 2026-11-29, implementation pending.
