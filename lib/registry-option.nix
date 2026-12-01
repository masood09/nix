# Registry option builder — for a module whose ports, UIDs and GIDs the Registry
# (lib/registry.nix) decides. The module keeps its options, so its body and other
# modules still read them, but no host can set them.
{
  lib,
  # Only the fixture tests pass another table.
  table ? import ./registry.nix,
}: let
  # The description every Registry-backed option carries. The option check
  # (registry-option-check.nix) recognises such an option by this text and reads the
  # identity out of it, so the description decides which identity a value is judged
  # against. An option declared without this helper is outside that check, which is
  # why the guide points every numbered option at it.
  describeIdentity = name: "Taken from the Registry (lib/registry.nix, identity ${name}). Change the number there; a host needing a different number is a new identity.";

  # The identity a description names, or null when the text is not the standard
  # one, in which case the option is not Registry-backed.
  identityOf = description: let
    match = builtins.match "Taken from the Registry \\(lib/registry\\.nix, identity ([^)]+)\\)\\. Change the number there; a host needing a different number is a new identity\\." description;
  in
    if match == null
    then null
    else builtins.head match;
in {
  inherit describeIdentity identityOf;

  # forIdentity: everything a module takes from one identity, which is named once
  # so that the description and the numbers cannot disagree.
  #
  # Arguments:
  #   name - the Registry identity
  #
  # Returns:
  #   entry  - the identity's Registry entry, to set the options from
  #   gid    - the identity's group number: its `gid` where the entry lists one,
  #            else its uid's number where that is `assigned`. An `upstream` uid
  #            alone says nothing about the group, which may be a shared one such
  #            as `media`, so reading `gid` then fails: take the number from the
  #            identity that owns the group.
  #   option - type -> a read-only option for one of its numbers
  #
  # Set each option under `config`, not as the option's `default`: that keeps
  # every number visibly defined in one place. `readOnly` rejects a host's
  # definition either way, because NixOS counts a default as one.
  forIdentity = name: let
    entry = table.identities.${name};
  in {
    inherit entry;

    gid =
      if entry ? gid
      then entry.gid.number
      else if entry.uid.origin == "assigned"
      then entry.uid.number
      else throw "Registry identity ${name} has an upstream uid and no gid, so the table does not say what its group is. Take the number from the identity that owns the group.";

    option = type:
      lib.mkOption {
        inherit type;
        readOnly = true;
        description = describeIdentity name;
      };
  };
}
