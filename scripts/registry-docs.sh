#!/usr/bin/env bash
# registry-docs.sh — keep the allocation document in step with the allocation table.
#
# Interface:
#   registry-docs.sh print   the regions as the table renders them today
#   registry-docs.sh check   compare docs/service-registry.org with that render;
#                            exit non-zero naming every row that disagrees
#   registry-docs.sh render  rewrite the generated regions of the document in place
#
# Which side is which: modules/shared/registry.nix is the allocation table — the
# only place a port, a service id or a domain prefix is written, and the value
# every service module's option default reads. docs/service-registry.org is its
# rendered view. A row here that disagrees with the table is a stale document, not
# a config problem. (docs/adr/0001)
#
# Regeneration is explicit and never implicit: an evaluation cannot write a file,
# and a render that happened during evaluation would make it impossible to tell
# which side moved. `just test` runs `check` so a forgotten `just registry` fails
# a gate instead of shipping a table that no longer matches the fleet.
#
# Both commands reach the table the way `just test` already does — by evaluating a
# host configuration and reading its `config.homelab.registry` — so the document is
# compared against what the modules actually read, not against a re-read of the
# source file. Any host works: the table is fleet-wide and host-independent.
set -euo pipefail

MODE="${1:-}"
case "$MODE" in
    print | check | render) ;;
    *)
        echo "usage: registry-docs.sh print|check|render" >&2
        exit 2
        ;;
esac

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOC="docs/service-registry.org"
NIX="nix --extra-experimental-features nix-command --extra-experimental-features flakes"

# Everything below reads the flake itself, so a dirty working tree is rendered and
# checked as it stands: getFlake archives the uncommitted tree too, which is what
# makes `just registry` useful before a table change is committed.
read -r -d '' NIX_EXPR <<'NIX' || true
let
  self = builtins.getFlake (toString ./.);
  docs = import (self + /lib/registry-docs.nix) { lib = self.inputs.nixpkgs.lib; };
  # Any host: homelab.registry is the same table on all of them.
  host = builtins.head (builtins.attrNames self.nixosConfigurations);
  registry = self.nixosConfigurations.${host}.config.homelab.registry;
in
  MODE_HERE
NIX

case "$MODE" in
    print)
        body="docs.render registry"
        ;;
    check)
        body="builtins.concatStringsSep \"\n\" (docs.drift registry (builtins.readFile (self + /$DOC)))"
        ;;
    render)
        body="docs.file registry (builtins.readFile (self + /$DOC))"
        ;;
esac

render() {
    (cd "$REPO" && $NIX eval --impure --raw --expr "${NIX_EXPR/MODE_HERE/$body}")
}

case "$MODE" in
    print)
        render
        ;;
    check)
        problems="$(render)"
        if [ -z "$problems" ]; then
            echo "✅ $DOC matches the allocation table (modules/shared/registry.nix)"
            exit 0
        fi
        echo "❌ $DOC has drifted from the allocation table (modules/shared/registry.nix)."
        echo "   The table is the source of truth; run 'just registry' to regenerate the document."
        echo ""
        printf '%s\n' "$problems"
        exit 1
        ;;
    render)
        tmp="$(mktemp)"
        trap 'rm -f "$tmp"' EXIT
        render >"$tmp"
        # Say so when the splice had nothing to do. A region whose markers are
        # missing is left where it is — the splice cannot guess where it ends — and
        # `check` is what reports that.
        if cmp -s "$tmp" "$REPO/$DOC"; then
            echo "✅ $DOC already matches the allocation table; nothing to write"
        else
            cat "$tmp" >"$REPO/$DOC"
            echo "✅ rewrote the generated regions of $DOC from modules/shared/registry.nix"
        fi
        ;;
esac
