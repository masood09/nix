# The revision stamp, pinned. lib/fleet.nix swaps its own stamp module for this
# one when `just eval-diff` builds both sides of a comparison.
#
# The fleet writes the flake's short revision and commit time into every host, so
# the same configuration hashes differently at two revisions: the revision reaches
# the system derivation through the `nixos-version` tool nixpkgs builds into it, and
# the commit time through the Alloy auto-upgrade status script. Writing one fixed
# pair on both sides neutralises exactly those two, so a difference between two
# revisions' derivations can only be a difference in the configuration.
#
# `mkForce` because the point is that no host can undo the pin. It replaces the
# fleet's own values, not any value a host sets for itself, and only a pinned
# build ever sees this module: a deployed host keeps its real revision.
{lib, ...}: {
  system = {configurationRevision = lib.mkForce "eval-diff";};
  homelab = {services = {alloy = {flakeCommitTimestamp = lib.mkForce 0;};};};
}
