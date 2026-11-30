#!/usr/bin/env bash
# PROTOTYPE (wayfinder #148), throwaway. Prints the state each shape sees.
# Run from the repo root: ./lib/registry-prototype/run.sh
set -euo pipefail
dir=$(cd "$(dirname "$0")" && pwd)
ev() {
  nix eval --impure --json --expr "
    let lib = (builtins.getFlake (toString ./.)).inputs.nixpkgs.lib;
    in $1" | jq .
}

echo "=== (a) central table: derived state (no host evaluated)"
ev "let r = import $dir/a-central/registry.nix {inherit lib;}; in {
  inherit (r) nextFree outOfBlock;
  collisions = builtins.attrNames r.collisions;
  rows = map (x: \"\${x.identity}.\${x.name} = \${toString x.number}\") r.rows;
}"

echo "=== (a) actual's module reads its defaults from the table"
ev "(lib.evalModules { modules = [ $dir/a-central/actual-options.nix ]; }).config.homelab.services.actual"

echo "=== (b) per-module claims: fleet check over 4 simulated hosts"
ev "import $dir/b-claims/fleet.nix {inherit lib;}"
