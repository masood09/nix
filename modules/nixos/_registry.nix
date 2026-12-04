# Registry — asserts on every NixOS host that the table passes its check
# (lib/registry-check.nix) and holds every number coverage reads from this host,
# so that no deploy or weekly auto-upgrade can apply a collision, or an
# unregistered port or ID that coverage reads (lib/registry-coverage.nix says
# what it cannot see). CI checks a push to main only once it has landed. A stale
# listing is deliberately not asserted here: it fails `just preflight`, and so
# `just deploy`, but never the auto-upgrade or a direct nixos-rebuild.
{
  config,
  lib,
  ...
}: let
  table = import ../../lib/registry.nix;

  tableFailures =
    (import ../../lib/registry-check.nix {
      inherit lib;
      inherit (config) ids;
    }).check
    table;

  # Coverage reads the table's entries, so a malformed one could stop the
  # evaluation and hide the table check's report of it.
  coverageFailures =
    lib.optionals (!(lib.any (f: f.kind == "malformed") tableFailures))
    ((import ../../lib/registry-coverage.nix {inherit lib;}).check table (import ../../lib/registry-facts.nix config));
in {
  config = {
    assertions =
      map (failure: {
        assertion = false;
        inherit (failure) message;
      })
      (tableFailures ++ coverageFailures);
  };
}
