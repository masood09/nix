#!/usr/bin/env bash
# Compare a NixOS host's evaluated ports, uids and gids between a git revision
# and the working tree.
#
# Exit status: 0 no difference, 1 difference, 2 the comparison could not be made.
#
# A flake leaves out untracked files, so untracked .nix files stop the run.
# Gitignored files are left out too, without notice. What is collected, and
# what "no difference" does not cover: lib/eval-values.nix.

set -Eeuo pipefail
# Any other failure must not look like a difference.
trap 'exit 2' ERR

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "usage: $0 <host> [base-rev, default main]" >&2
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

# Both sides use the working tree's eval-values.nix, so they stay comparable
# even when the base revision lacks it.
evaluate() {
    nix --extra-experimental-features 'nix-command flakes' eval --impure --json \
        "$1#nixosConfigurations.${host}.config" \
        --apply "import $PWD/lib/eval-values.nix" >"$2.raw"
    jq -S . "$2.raw" >"$2"
}

evaluate "git+file://$PWD?rev=$rev" "$work/base.json"
evaluate . "$work/worktree.json"

# Identical on both sides, these would hide a change, so name them.
skipped=$(jq -r '.homelab | to_entries[] | select(.value == "<unevaluable>") | .key' \
    "$work/base.json" "$work/worktree.json" | sort -u)
if [ -n "$skipped" ]; then
    printf 'eval-diff: not compared, failed to evaluate:\n%s\n' "$skipped" >&2
fi

status=0
diff -u --label "$base" --label worktree "$work/base.json" "$work/worktree.json" || status=$?
case $status in
    0) echo "eval-diff: $host: no difference against $base in what lib/eval-values.nix collects" ;;
    1) exit 1 ;;
    *) exit 2 ;;
esac
