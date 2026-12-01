# The registry-table flake check: a derivation that evaluates only when every
# fixture test passes. The tests run at eval time, so nothing is built from them.
{pkgs}: let
  inherit (pkgs) lib;

  failed = import ./registry-check.nix {inherit lib;};

  report = f: "${f.name}\n  expected: ${builtins.toJSON f.expected}\n  got:      ${builtins.toJSON f.result}";
in
  if failed == []
  then pkgs.runCommandLocal "registry-table" {} "touch $out"
  else throw "Registry table check: ${toString (lib.length failed)} fixture test(s) failed\n\n${lib.concatMapStringsSep "\n\n" report failed}\n"
