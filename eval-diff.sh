#!/usr/bin/env bash
# Compare one NixOS host between a git revision and the working tree, two ways:
# the ports, uids and gids lib/eval-values.nix collects, and the host's whole
# system derivation.
#
# Exit status: 0 no difference in either comparison, 1 a difference, 2 the
# comparison could not be made.
#
# Both sides are read through flake.nix's `pinnedHosts`, which writes one fixed
# revision stamp (lib/eval-diff-stamp.nix) into every host in place of the
# flake's own short revision and commit time. Without that pin the same
# configuration hashes differently at two revisions, which would make every
# comparison a difference. Nothing else a revision carries was seen to reach a
# derivation: a stable host and ixian each hash identically across a docs-only
# commit. Nothing is filtered out of the comparison, so a base revision older
# than the pin stops the run instead of looking unchanged.
#
# Each side is evaluated from its own flake, lock file included. Neither side is
# built or deployed: only the .drv paths are compared.
#
# A flake leaves out untracked files, so untracked .nix files stop the run.
# Gitignored files are left out too, without notice. What the value comparison
# collects, and what "no difference" does not cover for it: lib/eval-values.nix.

set -Eeuo pipefail
# Any other failure must not look like a difference.
trap 'exit 2' ERR

case "${1:-}" in
    -h | --help)
        # The header comment is the help text, so it is printed rather than copied.
        # Comment lines are read until the comments stop: a blank line inside the
        # header cannot truncate it, and the text stays in one place.
        awk 'NR > 1 {
            if ($0 ~ /^#/) {
                sub(/^# ?/, "")
                print
                next
            }
            if ($0 !~ /[^[:space:]]/) {
                print
                next
            }
            exit
        }' "${BASH_SOURCE[0]}"
        exit 0
        ;;
esac

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "usage: $0 <host> [base-rev, default main]" >&2
    echo "       $0 --help" >&2
    exit 2
fi

cd "$(dirname "${BASH_SOURCE[0]}")"
host=$1
base=${2:-main}
rev=$(git rev-parse --verify --quiet "${base}^{commit}") || {
    echo "eval-diff: unknown revision: $base" >&2
    exit 2
}

untracked=$(git ls-files --others --exclude-standard -- '*.nix')
if [ -n "$untracked" ]; then
    printf 'eval-diff: untracked files would not be evaluated (git add -N them):\n%s\n' "$untracked" >&2
    exit 2
fi

# A fresh directory per run, so concurrent runs cannot overwrite each other.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# One evaluation per side, both through lib/eval-diff-expr.nix: the collected
# values and the pinned derivation's .drv path. `--impure` is only for importing
# the working tree's lib/eval-values.nix, which keeps the two sides comparable
# even when the base revision lacks it.
side() {
    nix --extra-experimental-features 'nix-command flakes' eval --impure --json \
        --expr "import $PWD/lib/eval-diff-expr.nix {
          apply = import $PWD/lib/eval-values.nix;
          flakeUrl = \"$1\";
          host = \"$2\";
        }"
}

side "git+file://$PWD?rev=$rev" "$host" >"$work/base.json"
side "git+file://$PWD" "$host" >"$work/worktree.json"

for name in base worktree; do
    jq -S '.values' "$work/$name.json" >"$work/$name.values.json"
done
drv_base=$(jq -er .drvPath "$work/base.json")
drv_work=$(jq -er .drvPath "$work/worktree.json")

# Identical on both sides, these would hide a change, so name them.
skipped=$(jq -r '.homelab | to_entries[] | select(.value == "<unevaluable>") | .key' \
    "$work/base.values.json" "$work/worktree.values.json" | sort -u)
if [ -n "$skipped" ]; then
    printf 'eval-diff: not compared, failed to evaluate:\n%s\n' "$skipped" >&2
fi

value_status=0
diff -u --label "$base" --label worktree "$work/base.values.json" "$work/worktree.values.json" ||
    value_status=$?
case $value_status in
    0 | 1) ;;
    *)
        echo "eval-diff: $host: the value comparison could not be made" >&2
        exit 2
        ;;
esac

if [ "$value_status" = 1 ]; then
    echo "eval-diff: $host: the collected values differ, see the diff above"
fi

if [ "$drv_base" != "$drv_work" ]; then
    printf 'eval-diff: %s: the system derivation differs\n' "$host"
    printf '  base:     %s\n' "$drv_base"
    printf '  worktree: %s\n' "$drv_work"
    printf '  inspect it with, for example: nix run nixpkgs#nix-diff -- %s %s\n' \
        "$drv_base" "$drv_work"
fi

if [ "$value_status" = 0 ] && [ "$drv_base" = "$drv_work" ]; then
    echo "eval-diff: $host: no difference against $base, in the collected values or in the system derivation"
    exit 0
fi

exit 1
