# Domain Docs

How the engineering skills should consume this repo's domain documentation when exploring the codebase.

## Before exploring, read these

- **`GLOSSARY.md`** at the repo root
- **`docs/adr/`**: read ADRs that touch the area you're about to work in

If any of these files don't exist, **proceed silently**. Don't flag their absence; don't suggest creating them upfront. The `/domain-modeling` skill (reached via `/grill-with-docs` and `/improve-codebase-architecture`) creates them lazily when terms or decisions actually get resolved.

## File structure

Single-context repo:

```
/
├── GLOSSARY.md
├── docs/adr/
│   ├── 0001-one-nix-table-allocates-ports-and-service-ids.md
│   └── 0003-mcp-servers-are-loopback-only-behind-litellm.md
├── machines/
├── modules/
└── nix/
```

## Use the glossary's vocabulary

When your output names a domain concept (in an issue title, a refactor proposal, a hypothesis, a test name), use the term as defined in `GLOSSARY.md`. Don't drift to synonyms the glossary explicitly avoids.

If the concept you need isn't in the glossary yet, that's a signal: either you're inventing language the project doesn't use (reconsider) or there's a real gap (note it for `/domain-modeling`).

## Flag ADR conflicts

If your output contradicts an existing ADR, surface it explicitly rather than silently overriding:

> _Contradicts ADR-0007 (event-sourced orders), but worth reopening because…_

## Repo note: existing prose is Org-mode

Operational and architectural prose in this repo already exists as Org files under `docs/` (`architecture.org`, `service-registry.org`, `backup.org`, `secrets-rotation.org`, `inventory.org`) and under `machines/`, and stays authoritative for what it covers.

UID/GID and port allocations are the exception, and **ADR-0001** says why: they live in
the allocation table at `modules/shared/registry.nix`, which the modules read, and
`docs/service-registry.org` is that table's generated document (`just registry`
regenerates it, `just test` fails if it has drifted). Read the allocations from the
table; read the Org file for the reasoning attached to a number, and never edit a row
inside one of its generated regions. Neither is a place a glossary or an ADR restates.

`GLOSSARY.md` and `docs/adr/` are new markdown surfaces for **terminology and decisions**, not a place to restate infrastructure facts that already live in those Org files. When `/domain-modeling` resolves a term, link to the relevant Org doc rather than duplicating it.
