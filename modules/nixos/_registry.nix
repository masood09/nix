# Registry — asserts the table check (lib/registry-check.nix) on every NixOS
# host, so that no deploy or weekly auto-upgrade can apply a table with a
# collision or a misplaced number. Nothing in CI checks a push. A stale listing
# is deliberately not asserted here: it fails `just preflight`, and so
# `just deploy`, but never the auto-upgrade or a direct nixos-rebuild.
{
  config,
  lib,
  ...
}: let
  failures = (import ../../lib/registry-check.nix {
    inherit lib;
    inherit (config) ids;
  }).check (import ../../lib/registry.nix);
in {
  config = {
    assertions =
      map (failure: {
        assertion = false;
        inherit (failure) message;
      })
      failures;
  };
}
