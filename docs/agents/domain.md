# Domain Docs

How skills use this repo's domain docs when exploring.

## Before exploring, read these

- **`GLOSSARY.md`** at the repo root
- **`docs/adr/`**: ADRs touching the area you're working in

If either is missing, **proceed silently**: don't flag it or suggest creating it. `/domain-modeling` (via `/grill-with-docs`, `/improve-codebase-architecture`) creates them when terms or decisions get resolved.

## File structure

Single-context repo: `GLOSSARY.md` and `docs/adr/` at the root, beside `machines/`, `modules/`, `nix/`.

## Use the glossary's vocabulary

Name domain concepts (in issue titles, proposals, hypotheses, test names) with `GLOSSARY.md`'s terms, not the synonyms it lists to avoid. A concept missing from the glossary means you're inventing language (reconsider) or found a real gap (note it for `/domain-modeling`).

## Flag ADR conflicts

If your output contradicts an ADR, say so explicitly:

> _Contradicts ADR-0007 (event-sourced orders), but worth reopening because…_

## Repo note: existing prose is Org-mode

Operational and architectural prose lives in Org files under `docs/` and `machines/` and stays authoritative. Port and UID/GID allocations belong to the Registry (`docs/agents/registry.md`). `GLOSSARY.md` and `docs/adr/` hold **terminology and decisions** only; link to the Org doc rather than restating its facts.
