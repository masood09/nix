# The revision stamp pin `just eval-diff` compares through (lib/fleet.nix,
# lib/eval-diff-stamp.nix), judged over the fleet by `just test`. Two judgments,
# because a comparison that is silently not pinned is worse than none: every
# pinned host must carry one stamp, and no pinned host may still carry its own
# revision. Only option values are read, so nothing is built and no host's
# derivation is forced.
{
  pkgs,
  # The NixOS hosts as flake.nix builds them for deployment, the installer ISO
  # left out: it is built from nixpkgs' own module list, carries no stamp, and has
  # no `homelab` options at all.
  hosts,
  # The same hosts with the pin applied (flake.nix's `pinnedHosts`).
  pinned,
}: let
  inherit (pkgs) lib;

  # Read from the host rather than from the flake's own attributes, so this
  # follows the stamp wherever the builders get it from.
  stampOf = config: {
    revision = config.system.configurationRevision;
    timestamp = config.homelab.services.alloy.flakeCommitTimestamp;
  };

  names = lib.attrNames hosts;

  # The pinned stamp is whatever the pinned hosts agree on: the judgment is that
  # they agree, and that it is not each host's own value.
  stamps = lib.listToAttrs (map (name: {
      inherit name;
      value = stampOf pinned.${name}.config;
    })
    names);

  varied =
    map
    (
      key: let
        values = map (name: stamps.${name}.${key}) names;
      in
        if lib.length (lib.unique values) == 1
        then null
        else ''
          Revision stamp: the pinned hosts do not carry one ${key}: ${
            lib.concatStringsSep ", " (map (name: "${name}=${lib.toJSON stamps.${name}.${key}}") names)
          }. The stamp is what makes two revisions comparable at all, so a stamp that
          varies between hosts, or between runs of the same host, reports a difference
          in every host.
        ''
    )
    ["revision" "timestamp"];

  unpinned =
    map
    (name: let
      deployed = stampOf hosts.${name}.config;
      pinnedStamp = stamps.${name};
    in
      if
        deployed.revision
        == pinnedStamp.revision
        || deployed.timestamp == pinnedStamp.timestamp
      then ''
        Revision stamp: ${name} carries its own revision ${lib.toJSON deployed.revision}
        and commit timestamp ${lib.toJSON deployed.timestamp} even in the pinned set, so
        the pin does not reach it. Comparing ${name} between two revisions would report a
        change in it whatever changed.
      ''
      else null)
    names;

  problems = lib.filter (problem: problem != null) (varied ++ unpinned);
in
  if problems == []
  then pkgs.runCommandLocal "revision-stamp" {} "touch $out"
  else throw (lib.concatStringsSep "\n\n" problems)
