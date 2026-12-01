# Registry option builder - for a module whose ports, UIDs and GIDs the Registry
# (lib/registry.nix) decides. The module keeps its options, so its body and other
# modules still read them, but no host can set them.
{
  lib,
  # Only the fixture tests pass another table.
  table ? import ./registry.nix,
}: let
  # The description every Registry-backed option carries, in two pieces so that the
  # text recognising it is the text producing it. The option check
  # (registry-option-check.nix) recognises such an option by `marker` and reads the
  # identity out of the whole, so the description decides which identity a value is
  # judged against. An option declared without this helper is outside that check,
  # which is why the guide points every numbered option at it.
  marker = "Taken from the Registry (lib/registry.nix, identity ";
  closing = "). Change the number there; a host needing a different number is a new identity.";

  describeIdentity = name: marker + name + closing;

  # `marker` and `closing` read as literals in a match pattern. Backslash first, so
  # that the escapes put in later are not escaped again.
  asLiteral = text: let
    metachars = ["\\" "." "*" "+" "?" "^" "$" "(" ")" "[" "]" "{" "}" "|"];
  in
    builtins.foldl'
    (escaped: char: builtins.replaceStrings [char] ["\\${char}"] escaped)
    text
    metachars;

  # What a description says about itself: null when the option is not
  # Registry-backed; {identity = null; standard = false;} where it carries the marker
  # but not the whole text, which is a Registry-backed option whose identity the
  # helper cannot read; and {identity = name; standard = true;} for the description it
  # writes. Matching the marker alone is what keeps a description padded with extra
  # prose from passing unseen; saying what is wrong is the option check's job.
  readDescription = description:
    if !lib.strings.hasPrefix marker description
    then null
    else let
      match = builtins.match ("^" + asLiteral marker + "([^)]+)" + asLiteral closing + "$") description;
    in
      if match == null
      then {
        identity = null;
        standard = false;
      }
      else {
        identity = builtins.head match;
        standard = true;
      };

  # The identity the standard description names, or null for any other text.
  identityOf = description: let
    read = readDescription description;
  in
    if read == null || read.identity == null
    then null
    else read.identity;
in {
  inherit
    describeIdentity
    identityOf
    readDescription
    ;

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
