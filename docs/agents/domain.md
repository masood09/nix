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
│   ├── 0001-one-flake-for-all-machines.md
│   └── 0002-sops-nix-for-all-secrets.md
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

Operational and architectural prose in this repo already exists as Org files under `docs/` (`architecture.org`, `backup.org`, `secrets-rotation.org`, `inventory.org`) and under `machines/`, and stays authoritative for what it covers. UID/GID and port allocations are declared in the Registry table, `lib/registry.nix`: add or change one there and run `just registry` (`just preflight` fails on a collision, a number outside its Block, or a stale listing). `docs/service-registry.org` is its generated, read-only view, including the next free number per Block. Never take an allocation from a glossary or an ADR.

`GLOSSARY.md` and `docs/adr/` are new markdown surfaces for **terminology and decisions**, not a place to restate infrastructure facts that already live in those Org files. When `/domain-modeling` resolves a term, link to the relevant Org doc rather than duplicating it.
