#!/usr/bin/env bash
# Compare a NixOS host's evaluated ports, uids and gids between a git revision
# and the working tree. Exits 0 when they match and 1 when they differ.
# What is collected, and what is not: lib/eval-values.nix.

set -euo pipefail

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

# A flake sees only tracked files, so a new file would be left out silently.
untracked=$(git ls-files --others --exclude-standard -- '*.nix')
if [ -n "$untracked" ]; then
    printf 'eval-diff: untracked files are not evaluated (git add -N them):\n%s\n' "$untracked" >&2
fi

# A fresh directory per run, so concurrent runs cannot overwrite each other.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Both sides use the working tree's eval-values.nix, so they stay comparable
# even when the base revision lacks it.
evaluate() {
    nix --extra-experimental-features 'nix-command flakes' eval --impure --json \
        "$1#nixosConfigurations.${host}.config" \
        --apply "import $PWD/lib/eval-values.nix" >"$2.raw" || exit 2
    jq -S . "$2.raw" >"$2"
}

evaluate "git+file://$PWD?rev=$rev" "$work/base.json"
evaluate . "$work/worktree.json"

if diff -u --label "$base" --label worktree "$work/base.json" "$work/worktree.json"; then
    echo "eval-diff: $host: no change in ports, uids or gids against $base"
else
    exit 1
fi
