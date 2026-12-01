# The option check: what every Registry-backed option on a NixOS host must look
# like. A pure function from (table, option facts) to failures;
# registry-option-facts.nix reads the facts from a host, and lib/tests holds the
# fixtures. Terms are defined in GLOSSARY.md.
#
# An option is Registry-backed when its description carries the opening that
# registry-option.nix writes. Each one must be read-only, declare no default, state
# the identity it means in that helper's whole sentence, and hold a number that
# identity holds for the role its name states: a user ID, a group ID, or a port.
# That catches a hand-rolled option, and a copied module that describes one service
# while taking another's number. A description carrying the opening but cut short or
# padded with extra prose is itself a failure, so an option cannot slip past the
# check by its text alone.
#
# Unlike Coverage, which asks whether the table holds a number at all, this asks
# whether the option holds one its own identity holds: a number another identity
# holds fails here even when the table has it. Options of a disabled service are
# judged too, because a migrated module declares its options whatever the service is
# doing on that host.
{
  lib,
  tableFile ? "lib/registry.nix",
}: let
  helper = import ./registry-option.nix {inherit lib;};

  # The role an option serves, read from the last name in its option path. The type
  # cannot say it: `types.port` is `types.ints.u16`, so the two Number spaces look
  # alike in a declaration. These are the names the migrated modules use; an ID option
  # named otherwise is judged as a port option, which fails unless the identity
  # happens to hold that same number as a port. Each role also carries the prose a
  # failure names it with, so a message does not re-derive it from a space and a half.
  portRole = {
    space = "ports";
    half = null;
    rolePhrase = "port";
    numbersPhrase = "port";
    otherSpacePhrase = "user or group ID";
    otherHalf = null;
    otherHalfPhrase = null;
  };

  idRoles = {
    userId = {
      space = "ids";
      half = "uid";
      rolePhrase = "user ID";
      numbersPhrase = "ID";
      otherSpacePhrase = "port";
      otherHalf = "gid";
      otherHalfPhrase = "group ID";
    };
    uid = idRoles.userId;
    groupId = {
      space = "ids";
      half = "gid";
      rolePhrase = "group ID";
      numbersPhrase = "ID";
      otherSpacePhrase = "port";
      otherHalf = "uid";
      otherHalfPhrase = "user ID";
    };
    gid = idRoles.groupId;
  };

  roleNameOf = path: lib.findFirst (name: lib.hasSuffix ".${name}" path) null (lib.attrNames idRoles);

  roleOf = path: let
    name = roleNameOf path;
  in
    if name == null
    then portRole
    else idRoles.${name};

  # The other Number space from one.
  otherSpace = space:
    if space == "ids"
    then "ports"
    else "ids";

  # How much of a faulty table this check reads. A malformed entry is the table
  # check's to report, and registry-check.nix's own reason for turning a bad shape
  # into a failure applies here too: an evaluation error would hide every report.
  # So only an integer counts as a number, and a section that is not a set reads as
  # an empty one.
  entryOf = table: identity: let
    entry = table.identities.${identity} or null;
  in
    if lib.isAttrs entry
    then entry
    else {};

  portsOf = table: identity: let
    ports = (entryOf table identity).ports or null;
  in
    if lib.isAttrs ports
    then ports
    else {};

  # One half of an identity's ID, or nothing where the table says the identity has
  # no group of its own: an `assigned` uid is its own group, while an `upstream`
  # uid alone says nothing about the group, which may belong to another identity.
  idNumbers = table: identity: half: let
    entry = entryOf table identity;
    number = (entry.${half} or {}).number or null;
  in
    if entry ? ${half}
    then lib.optional (lib.isInt number) number
    else if half == "gid" && entry.uid.origin or null == "assigned" && lib.isInt (entry.uid.number or null)
    then [entry.uid.number]
    else [];

  # Every ID number an identity has.
  bothIdNumbers = table: identity:
    (idNumbers table identity "uid") ++ (idNumbers table identity "gid");

  portNumbers = table: identity:
    lib.concatMap (p: let
      range =
        if lib.isAttrs (p.range or null)
        then p.range
        else null;
    in
      if range != null && lib.isInt (range.from or null) && lib.isInt (range.to or null)
      then lib.range range.from range.to
      else lib.optional (lib.isInt (p.number or null)) p.number)
    (lib.attrValues (portsOf table identity));

  # The numbers an option may hold: its identity's port allocations, a range
  # expanded to every number between its ends, or one half of the identity's ID.
  # A `droppedPin` exception's `intended` is none of these: it never lands here.
  heldNumbers = table: identity: role:
    lib.sort lib.lessThan (lib.unique (
      if role.space == "ports"
      then portNumbers table identity
      else idNumbers table identity role.half
    ));

  # Where a number the option may not hold does belong to the same identity, so
  # that a failure can name it instead of only listing what would have passed.
  otherNumbers = table: identity: role:
    if role.space == "ports"
    then bothIdNumbers table identity
    else (portNumbers table identity) ++ (idNumbers table identity role.otherHalf);

  # Numbers as single numbers and ranges, for a message.
  showNumbers = numbers:
    if numbers == []
    then "none"
    else
      lib.concatMapStringsSep ", " (r:
        if r.from == r.to
        then toString r.from
        else "${toString r.from}-${toString r.to}")
      (lib.foldl' (runs: n: let
        last = lib.last runs;
      in
        if runs != [] && last.to + 1 == n
        then lib.init runs ++ [(last // {to = n;})]
        else
          runs
          ++ [
            {
              from = n;
              to = n;
            }
          ])
      [] (lib.sort lib.lessThan numbers));

  describe = f:
    {
      notReadOnly = "is Registry-backed but not read-only, so a host could set its own number";
      hasDefault = "is Registry-backed but declares a default, so its number is not the table's alone";
      unknownIdentity = "names identity ${f.identity}, which ${tableFile} does not have";
      notStandard = "carries the opening of the helper's description without its full sentence, so it does not state which identity it means";
      unset = "is a ${f.rolePhrase} option with no value here: no definition on this host, or a value that cannot be evaluated";
      notNumber = "holds something other than a number, so no Number can be read from it";
      unheld = "is ${toString f.value}, which identity ${f.identity} does not hold as a ${f.rolePhrase}; its ${f.numbersPhrase} numbers are ${f.held}";
      crossedSpace = "is ${toString f.value}, which identity ${f.identity} holds as a ${f.otherSpacePhrase}, but this option reads a ${f.rolePhrase}";
      wrongHalf = "is ${toString f.value}, identity ${f.identity}'s ${f.otherHalfPhrase}, not its ${f.rolePhrase}";
    }.${
      f.kind
    };

  fix = f:
    {
      notReadOnly = "declare it with the Registry helper's option, which is read-only.";
      hasDefault = "declare it with the Registry helper's option, which declares no default, and set it from the entry under config.";
      unknownIdentity = "name the identity the number belongs to, or add that entry to ${tableFile}.";
      notStandard = "let the helper write the description: its option builder sets this text, and nothing else need be added.";
      unset = "set it from the identity's entry, whatever the service is doing.";
      notNumber = "declare it with a Number type, and set it from the identity's entry.";
      unheld = "take the number from an entry that holds it, naming that identity in the description.";
      crossedSpace = "take a number identity ${f.identity} holds as a ${f.rolePhrase}.";
      wrongHalf = "take identity ${f.identity}'s ${f.rolePhrase} number, or name the identity that owns the group.";
    }.${
      f.kind
    };

  # A failure names the identity it judged against, which an unreadable description
  # cannot give.
  failure = facts: attrs: let
    result =
      attrs
      // {
        inherit (facts) host path;
        identity = attrs.identity or facts.identity or null;
        inherit tableFile;
      };
    named =
      if result.identity == null
      then result.path
      else "${result.path} (identity ${result.identity})";
  in
    result // {message = "${tableFile}: ${result.host}: ${named}, ${describe result}. Fix: ${fix result}";};

  # One Registry-backed option against the table. `facts.identity` is the identity
  # its description names, which is whose numbers the value is judged against
  # whichever module the option belongs to: a borrowed number is allowed by naming
  # the identity that owns it. An unknown identity has no numbers to judge against,
  # so only the missing entry is reported.
  judge = table: facts: let
    role = roleOf facts.path;
    held = heldNumbers table facts.identity role;
    known = table.identities ? ${facts.identity};
    value = builtins.tryEval facts.value;

    # Why a number the option may not hold is wrong: it belongs to the same identity
    # in the other space, or to its other ID half, or to neither.
    whyWrong = number: let
      other = otherNumbers table facts.identity role;
    in
      if !(lib.elem number other)
      then {
        kind = "unheld";
        held = showNumbers held;
      }
      else if role.space == "ids" && !(lib.elem number (portNumbers table facts.identity))
      then {
        kind = "wrongHalf";
        inherit (role) otherHalfPhrase;
      }
      else {
        kind = "crossedSpace";
        inherit (role) otherSpacePhrase;
      };
  in
    (lib.optionals (!facts.readOnly) [(failure facts {kind = "notReadOnly";})])
    ++ lib.optional facts.hasDefault (failure facts {kind = "hasDefault";})
    ++ lib.optional (!known) (failure facts {kind = "unknownIdentity";})
    ++ lib.optionals known (
      if !value.success || value.value == null
      then [
        (failure facts {
          kind = "unset";
          inherit (role) rolePhrase;
        })
      ]
      else if !(lib.isInt value.value)
      then [
        (failure facts {
          kind = "notNumber";
          inherit (role) rolePhrase;
        })
      ]
      else if lib.elem value.value held
      then []
      else [
        (failure facts
          (whyWrong value.value
            // {
              inherit (value) value;
              inherit (role) numbersPhrase rolePhrase;
            }))
      ]
    );

  # What a description says, as registry-option.nix reads it: null for an option that
  # is not Registry-backed, an identity for the helper's own sentence, and no identity
  # for a description carrying the helper's opening but not its whole text. The last is
  # judged as a fault rather than skipped, so padding the description cannot hide an
  # option from the check.
  readOf = description: helper.readDescription description;

  backedOf = facts: builtins.filter (f: readOf f.description != null) facts;

  check = table: facts:
    lib.concatMap (f: let
      read = readOf f.description;
    in
      if read.identity == null
      then [(failure f {kind = "notStandard";})]
      else judge table (f // {inherit (read) identity;}))
    (backedOf facts);

  # What to report for a whole fleet of hosts: null when every option matches. An
  # examination that found no Registry-backed option at all is itself a failure, so
  # that a description the check no longer reads shows up as a failure rather than an
  # empty pass. A failing report says how many options and hosts were examined; a
  # clean one says nothing, as coverage's does.
  fleet = table: facts: let
    backed = backedOf facts;
    hosts = lib.unique (map (f: f.host) backed);
    failures = check table facts;
    count = "${toString (lib.length backed)} option(s) across ${toString (lib.length hosts)} host(s)";
  in
    if backed == []
    then "Registry options: not judged, because none of the ${toString (lib.length facts)} option(s) examined carries the helper's description. The helper writes the options the Registry numbers, so this means no numbered option is declared through it, not that the fleet is clean."
    else if failures != []
    then "Registry options: ${toString (lib.length failures)} failure(s) over ${count}\n\n${lib.concatMapStrings (f: "${f.message}\n") failures}"
    else null;
in {
  inherit check fleet;
}
