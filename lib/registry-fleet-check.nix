# The registry flake check, run by `just test`: coverage over every NixOS host at
# once, so the whole fleet can be judged without building or deploying a host.
# Like the table check it runs at eval time, so nothing is built from it.
{
  pkgs,
  table,
  # The `nixosConfigurations` to judge.
  hosts,
}: let
  inherit (pkgs) lib;

  problem =
    (import ./registry-coverage.nix {inherit lib;}).fleet table
    (map (host: import ./registry-facts.nix host.config) (lib.attrValues hosts));
in
  if problem == null
  then pkgs.runCommandLocal "registry" {} "touch $out"
  else throw problem
