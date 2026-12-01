# One host, read two ways, from one evaluation of it: the ports and ids
# `lib/eval-values.nix` collects, and the .drv path of its pinned system
# derivation. `just eval-diff` calls this for both sides of a comparison.
#
# The host comes from `flake.pinnedHosts`, never from `flake.nixosConfigurations`:
# the flake writes its own short revision and commit time into every host, so two
# revisions hash differently for that reason alone. Both sides carry one fixed
# stamp instead (flake.nix, lib/eval-diff-stamp.nix). A flake older than that seam
# has nothing to read, so it throws: half a comparison must not look like a
# comparison that found nothing.
#
# Called with `--impure` so `apply` can be a function imported from the working
# tree, which keeps the two sides comparable when the base revision predates
# lib/eval-values.nix. The flake under comparison is still its own flake, with its
# own lock file. Nothing is built: only .drv paths are produced.
{
  apply,
  flakeUrl,
  host,
}: let
  flake = builtins.getFlake flakeUrl;
  inherit (flake) outputs;

  # Presence is tested before selecting, so a host whose own evaluation fails is
  # reported as that failure rather than as a missing seam.
  hasPin = outputs ? pinnedHosts;
  pinned = outputs.pinnedHosts or {};
  hasHost = pinned ? "${host}";

  config =
    if hasHost
    then pinned.${host}.config
    else if hasPin
    then
      builtins.throw ''
        eval-diff: ${flakeUrl} has no host ${host}. It has: ${
          builtins.concatStringsSep ", " (builtins.attrNames pinned)
        }
      ''
    else
      builtins.throw ''
        eval-diff: ${flakeUrl} has no pinnedHosts output. The revision stamp pin lives
        in lib/fleet.nix, so a flake older than it cannot have its derivations compared
        with another revision's.
      '';
in {
  drvPath = config.system.build.toplevel.drvPath;
  values = apply config;
}
