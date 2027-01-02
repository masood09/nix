# The table check: the rules a Registry table must meet, judged from the table
# alone, with no host config. Terms are defined in GLOSSARY.md.
#
# `check table` returns every failure at once, [] for a good table.
# `nextFree table` returns the next free number of each Block.
# `claimants table` indexes entry paths by number space and number.
# `place` and `blockSentence` say where a number sits, for coverage's failures.
#
# A table holds `identities`, `blocks`, `dynamicRange` and `exceptions`; any
# `derived` attribute is ignored. `ids` is NixOS's `config.ids`, and `tableFile`
# is the path that failures send the reader to.
{
  lib,
  ids,
  tableFile ? "lib/registry.nix",
}: let
  origins = ["assigned" "upstream"];
  spaces = ["ports" "ids"];
  protocols = ["tcp" "udp"];
  exceptionKinds = ["collision" "droppedPin" "reservedId"];
  # The sections of a table that map names to entries.
  sections = ["identities" "blocks" "exceptions"];

  sorted = lib.sort lib.lessThan;

  # ---- shapes ---------------------------------------------------------------

  # A wrong shape must become a failure: an evaluation error would hide all the
  # others. Each `...Problem` returns what is wrong, or null.

  hasInt = name: value: lib.isInt (value.${name} or null);

  hasText = name: value: lib.isString (value.${name} or null) && value.${name} != "";

  isBounded = value: hasInt "from" value && hasInt "to" value;

  isOrdered = value: isBounded value && value.from <= value.to;

  boundsProblem = value:
    if !(isBounded value)
    then "needs an integer from and to"
    else if !(isOrdered value)
    then "range ends before it starts"
    else null;

  originProblem = value:
    if lib.elem (value.origin or null) origins
    then null
    else ''origin must be "assigned" or "upstream"'';

  protocolsProblem = p: let
    listed = p.protocols or null;
  in
    if lib.isList listed && listed != [] && lib.all (x: lib.elem x protocols) listed
    then null
    else ''protocols must list "tcp", "udp" or both'';

  portProblem = p:
    if p ? number && p ? range
    then "has both number and range"
    else if !(p ? number || p ? range)
    then "has neither number nor range"
    else if p ? number && !(hasInt "number" p)
    then "number must be an integer"
    else if p ? range && !(isBounded p.range)
    then "range needs an integer from and to"
    else if p ? range && !(isOrdered p.range)
    then "range ends before it starts"
    else if originProblem p != null
    then originProblem p
    else protocolsProblem p;

  # An `assigned` uid already means that gid, so only a different one is news.
  isRedundantGid = entry: half: half == "gid" && entry.gid ? number && entry.uid.number or null == entry.gid.number;

  idProblem = entry: half:
    if !(entry.${half} ? number)
    then "has no number"
    else if !(hasInt "number" entry.${half})
    then "number must be an integer"
    else if isRedundantGid entry half
    then "a gid beside a uid is only for an upstream split"
    else originProblem entry.${half};

  # What an exception of either kind needs to explain itself.
  explanationProblem = e:
    if !(hasText "reason" e)
    then "reason must be a non-empty string"
    else if !(hasText "tracking" e)
    then "tracking must be a non-empty string"
    else null;

  exceptionProblem = e: let
    identities = e.identities or null;
  in
    if !(lib.elem (e.kind or null) exceptionKinds)
    then ''kind must be "collision", "droppedPin" or "reservedId"''
    else if e.kind == "reservedId"
    then
      if !(lib.isString (e.identity or null))
      then "identity must be a name"
      else if !(hasInt "number" e)
      then "number must be an integer"
      else if !(lib.isList (e.reservedFor or null) && e.reservedFor != [] && lib.all lib.isString e.reservedFor && lib.unique e.reservedFor == e.reservedFor)
      then "reservedFor must list the different NixOS names the number is reserved for"
      else explanationProblem e
    else if e.kind == "droppedPin"
    then
      if !(lib.isString (e.identity or null))
      then "identity must be a name"
      else if !(hasInt "intended" e)
      then "intended must be an integer"
      else if explanationProblem e != null
      then explanationProblem e
      else if !(lib.isAttrs (e.observed or null))
      then "observed must be a set of notes by host"
      else null
    else if !(lib.elem (e.space or null) spaces)
    then ''space must be "ports" or "ids"''
    else if !(hasInt "number" e)
    then "number must be an integer"
    else if !(lib.isList identities && lib.all lib.isString identities && lib.length identities >= 2 && lib.unique identities == identities)
    then "identities must name at least two different identities"
    else explanationProblem e;

  blockProblem = b:
    if !(lib.elem (b.space or null) spaces)
    then ''space must be "ports" or "ids"''
    else boundsProblem b;

  # What is wrong with the table's own layout.
  layoutProblems = table:
    lib.filter (p: p.problem != null) (
      map (name: {
        inherit name;
        problem =
          if lib.isAttrs (table.${name} or null)
          then null
          else "must be a set";
      })
      sections
      ++ [
        {
          name = "dynamicRange";
          problem = boundsProblem (table.dynamicRange or null);
        }
      ]
    );

  # The table with every faulty part of its layout left empty, which is what the
  # rules read. A null `dynamicRange` covers no number.
  readable = table: let
    faulty = map (p: p.name) (layoutProblems table);
  in
    table
    // lib.genAttrs sections (name:
      if lib.elem name faulty
      then {}
      else table.${name})
    // {
      dynamicRange =
        if lib.elem "dynamicRange" faulty
        then null
        else table.dynamicRange;
    };

  # ---- reading the table ----------------------------------------------------

  # The numbers that can be read from a port, uid or gid, as {from, to} spans. A
  # malformed one still takes these, so its shape cannot hide a collision or free
  # a number up. A backwards or half-written range takes what its ends suggest.
  spansOf = space: value: let
    ends = lib.filter lib.isInt [(value.range.from or null) (value.range.to or null)];
  in
    lib.optional (hasInt "number" value) {
      from = value.number;
      to = value.number;
    }
    ++ lib.optional (space == "ports" && ends != []) {
      from = lib.foldl' lib.min (lib.head ends) ends;
      to = lib.foldl' lib.max (lib.head ends) ends;
    };

  # Everything the identities declare, each with what is wrong with its shape.
  declarations = table:
    lib.concatLists (lib.mapAttrsToList (identity: entry: let
      declare = space: path: value: problem: spans: {
        inherit space identity path value problem spans;
      };
      unreadable = path: problem: declare null path {} problem [];
      ports = entry.ports or {};
    in
      if !(lib.isAttrs entry)
      then [(unreadable identity "must be a set")]
      else
        (
          if lib.isAttrs ports
          then
            lib.mapAttrsToList (role: p: declare "ports" "${identity}.ports.${role}" p (portProblem p) (spansOf "ports" p))
            ports
          else [(unreadable "${identity}.ports" "must be a set")]
        )
        ++ map (half:
          declare "ids" "${identity}.${half}" entry.${half} (idProblem entry half) (
            # A uid and a gid on one number are one claim.
            lib.optionals (!(isRedundantGid entry half)) (spansOf "ids" entry.${half})
          ))
        (lib.filter (half: entry ? ${half}) ["uid" "gid"])
        ++ map (key: unreadable "${identity}.${key}" "unknown key; an identity holds ports, uid and gid")
        (lib.attrNames (removeAttrs entry ["ports" "uid" "gid"])))
    table.identities);

  # The well-formed declarations, which the rules about one entry judge.
  allocationsOf = table:
    map (d: {
      inherit (d) space identity path;
      inherit (d.value) origin;
      inherit (lib.head d.spans) from to;
    })
    (lib.filter (d: d.problem == null) (declarations table));

  exceptionsOfKind = table: kind:
    lib.filterAttrs (_: e: exceptionProblem e == null && e.kind == kind) table.exceptions;

  # A dropped pin's `intended` number counts as taken: an upstream fix would make
  # it live. A broken exception that has one still takes it.
  droppedPins = table:
    lib.mapAttrsToList (name: e: let
      identity =
        if hasText "identity" e
        then e.identity
        else "exceptions.${name}";
    in {
      space = "ids";
      inherit identity;
      path = "${identity}.intended";
      spans = [
        {
          from = e.intended;
          to = e.intended;
        }
      ];
    }) (lib.filterAttrs (_: hasInt "intended") table.exceptions);

  # One claim per entry and number it takes.
  claimsOf = table:
    lib.unique (lib.concatMap (d:
      lib.concatMap (span:
        map (number: {
          inherit (d) space identity path;
          inherit number;
        }) (lib.range span.from span.to))
      d.spans)
    (declarations table ++ droppedPins table));

  # The names NixOS's `ids` table reserves each number for.
  reservations = lib.groupBy (r: toString r.number) (lib.concatMap (set:
    lib.mapAttrsToList (name: number: {
      inherit name number;
      path = "ids.${set}.${name}";
    })
    ids.${set}) ["gids" "uids"]);

  reservedFor = number: reservations.${toString number} or [];

  # ---- Blocks ---------------------------------------------------------------

  inBlock = number: block: number >= block.from && number <= block.to;

  overlaps = from: to: block: from <= block.to && to >= block.from;

  soundBlocks = table: lib.filterAttrs (_: b: blockProblem b == null) table.blocks;

  blocksOf = table: space: lib.filterAttrs (_: b: b.space == space) (soundBlocks table);

  isDynamic = table: from: to: table.dynamicRange != null && overlaps from to table.dynamicRange;

  # The lowest number in each Block that a new `assigned` entry could take, or
  # null when there is none.
  nextFreeFrom = claims: table:
    lib.mapAttrs (_: b: let
      taken = map (c: c.number) (lib.filter (c: c.space == b.space) claims);
      closed = n: b.space == "ids" && (isDynamic table n n || reservedFor n != []);
    in
      lib.findFirst (n: !(lib.elem n taken || closed n)) null (lib.range b.from b.to))
    (soundBlocks table);

  # ---- failures -------------------------------------------------------------

  describe = f:
    {
      malformed = "is malformed: ${f.problem or ""}";
      collision = "is claimed more than once";
      outsideBlock = "is assigned but not inside any ${toString f.space} Block";
      dynamicRange = "is assigned inside the Dynamic range";
      uidGidMismatch = "is a uid whose gid is ${toString (f.gid or null)}; only an upstream split may differ";
      reservedId = "is reserved by NixOS for another name";
      staleException = "is no longer shared by every claimant of collision exception ${f.exception or ""}";
      staleReservedId = "no longer matches reservedId exception ${f.exception or ""}: the identity must still claim it and NixOS must reserve it for exactly the names the exception lists";
    }.${
      f.kind
    };

  # Where the numbers `from` to `to` sit: the Blocks they touch, and the next
  # free number of each, or of every Block of the space when they touch none.
  # `from` is null for a failure about no number.
  placement = table: claims: space: from: to: let
    candidates = blocksOf table space;
    holding = lib.filterAttrs (_: b: from != null && overlaps from to b) candidates;
    shown = lib.attrNames (
      if holding == {}
      then candidates
      else holding
    );
  in {
    blocks = lib.attrNames holding;
    nextFree = lib.getAttrs shown (nextFreeFrom claims table);
  };

  # The Blocks of a placed failure, as a sentence.
  blockSentence = f: let
    showNext = name: let
      n = f.nextFree.${name};
    in "${name} (${
      if n == null
      then "full"
      else "next free ${toString n}"
    })";
    shown = lib.concatMapStringsSep ", " showNext (lib.attrNames f.nextFree);
  in
    if f.space == null
    then ""
    else if f.blocks == []
    then " Block: none; ${f.space} Blocks: ${shown}."
    else " Block: ${shown}.";

  message = f: let
    subject =
      if f.number == null
      then "an entry"
      else "${toString f.number} (${f.space})";
  in "${f.tableFile}: ${subject} ${describe f}. Claimed by: ${lib.concatStringsSep ", " f.claimants}.${blockSentence f}";

  # A failure carries its placement. `from` and `to` bound the numbers at fault.
  failure = table: claims: {
    from,
    to ? from,
    ...
  } @ args: let
    result =
      removeAttrs args ["from" "to"]
      // placement table claims args.space from to
      // {
        number =
          if from == to
          then from
          else "${toString from}-${toString to}";
        inherit tableFile;
      };
  in
    result // {message = message result;};

  # ---- rules ----------------------------------------------------------------

  malformed = table: claims: let
    badDeclarations = map (d: let
      # Read from the entry: a redundant gid makes no claim, yet has a number.
      numbers = spansOf d.space d.value;
    in
      failure table claims {
        kind = "malformed";
        inherit (d) space problem;
        from =
          if numbers == []
          then null
          else (lib.head numbers).from;
        claimants = [d.path];
      })
    (lib.filter (d: d.problem != null) (declarations table));

    # A broken exception still says which number and identities it is about.
    badExceptions = lib.concatLists (lib.mapAttrsToList (name: e: let
      problem = exceptionProblem e;
      isPin = hasInt "intended" e;
      space =
        if isPin || (e.kind or null) == "reservedId"
        then "ids"
        else if lib.elem (e.space or null) spaces
        then e.space
        else null;
      number =
        if isPin
        then e.intended
        else if space != null && hasInt "number" e
        then e.number
        else null;
      listed = e.identities or [];
      identities = lib.filter lib.isString (
        [(e.identity or null)]
        ++ (
          if lib.isList listed
          then listed
          else []
        )
      );
    in
      lib.optional (problem != null) (failure table claims {
        kind = "malformed";
        inherit space problem;
        from = number;
        claimants = ["exceptions.${name}"] ++ identities;
      }))
    table.exceptions);

    badBlocks = lib.mapAttrsToList (name: problem:
      failure table claims {
        kind = "malformed";
        space = null;
        from = null;
        inherit problem;
        claimants = ["blocks.${name}"];
      })
    (lib.filterAttrs (_: problem: problem != null) (lib.mapAttrs (_: blockProblem) table.blocks));
  in
    badDeclarations ++ badExceptions ++ badBlocks;

  badLayout = raw: table: claims:
    map (p:
      failure table claims {
        kind = "malformed";
        space = null;
        from = null;
        inherit (p) problem;
        claimants = [p.name];
      })
    (layoutProblems raw);

  # The identities taking a number, once per claim: an exception for a pair does
  # not match when one of the pair claims the number twice.
  holdersOf = claims: space: number:
    sorted (map (c: c.identity) (lib.filter (c: c.space == space && c.number == number) claims));

  excused = table: claims: space: number:
    lib.any (e:
      e.space
      == space
      && e.number == number
      && sorted e.identities == holdersOf claims space number)
    (lib.attrValues (exceptionsOfKind table "collision"));

  # Joins neighbouring numbers with the same claimants, so that two overlapping
  # ranges make one failure and not one per number.
  runs = shared:
    lib.foldl' (done: next: let
      last = lib.last done;
    in
      if done != [] && last.space == next.space && last.claimants == next.claimants && last.to + 1 == next.from
      then lib.init done ++ [(last // {inherit (next) to;})]
      else done ++ [next]) []
    (lib.sort (a: b:
      if a.space != b.space
      then a.space < b.space
      else a.from < b.from)
    shared);

  collisions = table: claims: let
    byNumber = lib.groupBy (c: "${c.space}:${toString c.number}") claims;
    isShared = group: let
      inherit (lib.head group) space number;
    in
      lib.length group > 1 && !(excused table claims space number);
    shared = map (group: let
      inherit (lib.head group) space number;
    in {
      inherit space;
      from = number;
      to = number;
      claimants = sorted (map (c: c.path) group);
    }) (lib.filter isShared (lib.attrValues byNumber));
  in
    map (run: failure table claims (run // {kind = "collision";})) (runs shared);

  # What an `assigned` allocation must meet, whoever else is in the table.
  assignedRules = table: claims:
    lib.concatMap (a: let
      fail = kind:
        failure table claims {
          inherit kind;
          inherit (a) space from to;
          claimants = [a.path];
        };
      holds = b: inBlock a.from b && inBlock a.to b;
      dynamic = a.space == "ids" && isDynamic table a.from a.to;
    in
      lib.optional (!(lib.any holds (lib.attrValues (blocksOf table a.space)))) (fail "outsideBlock")
      ++ lib.optional dynamic (fail "dynamicRange"))
    (lib.filter (a: a.origin == "assigned") (allocationsOf table));

  uidGidMismatches = table: claims: let
    allocations = allocationsOf table;
    gidOf = identity: lib.findFirst (a: a.path == "${identity}.gid") null allocations;
  in
    lib.concatMap (uid: let
      gid = gidOf uid.identity;
    in
      lib.optional (uid.path
        == "${uid.identity}.uid"
        && gid != null
        && lib.elem "assigned" [uid.origin gid.origin]) (failure table claims {
        kind = "uidGidMismatch";
        inherit (uid) space from;
        claimants = [uid.path gid.path];
        gid = gid.from;
      }))
    allocations;

  # Only identities' own numbers are judged. A dropped pin's `intended` never
  # lands on a host, and nixflix intends some numbers NixOS reserves for others.
  reservedNames = a: sorted (lib.unique (map (r: r.name) (lib.filter (r: r.name != a.identity) (reservedFor a.from))));

  # A reservedId exception excuses one identity's claim on one number, for exactly
  # the names NixOS reserves it for: a new reservation makes the claim fail again.
  reservedExcused = table: a:
    lib.any (e:
      e.identity == a.identity && e.number == a.from && sorted e.reservedFor == reservedNames a)
    (lib.attrValues (exceptionsOfKind table "reservedId"));

  reservedIds = table: claims:
    lib.concatMap (a: let
      others = lib.filter (r: r.name != a.identity) (reservedFor a.from);
    in
      lib.optional (a.space == "ids" && others != [] && !(reservedExcused table a)) (failure table claims {
        kind = "reservedId";
        inherit (a) space from;
        claimants = [a.path] ++ map (r: r.path) others;
      }))
    (allocationsOf table);

  staleExceptions = table: claims: let
    stale = _: e: let
      holders = holdersOf claims e.space e.number;
    in
      !(lib.all (i: lib.elem i holders) e.identities);
  in
    lib.mapAttrsToList (name: e:
      failure table claims {
        kind = "staleException";
        inherit (e) space;
        from = e.number;
        exception = name;
        claimants = sorted e.identities;
      })
    (lib.filterAttrs stale (exceptionsOfKind table "collision"));

  staleReservedIds = table: claims: let
    stale = _: e:
      !(lib.any (a: a.space == "ids" && a.identity == e.identity && a.from == e.number && reservedNames a == sorted e.reservedFor) (allocationsOf table));
  in
    lib.mapAttrsToList (name: e:
      failure table claims {
        kind = "staleReservedId";
        space = "ids";
        from = e.number;
        exception = name;
        claimants = ["${e.identity}.uid"];
      })
    (lib.filterAttrs stale (exceptionsOfKind table "reservedId"));
in {
  check = raw: let
    table = readable raw;
    claims = claimsOf table;
  in
    badLayout raw table claims
    ++ lib.concatMap (rule: rule table claims) [
      malformed
      collisions
      assignedRules
      uidGidMismatches
      reservedIds
      staleExceptions
      staleReservedIds
    ];

  nextFree = raw: let
    table = readable raw;
  in
    nextFreeFrom (claimsOf table) table;

  # Who claims each number, by space: `ids."3000"` lists entry paths.
  claimants = raw:
    lib.mapAttrs (_: claims:
      lib.mapAttrs (_: group: sorted (map (c: c.path) group))
      (lib.groupBy (c: toString c.number) claims))
    (lib.groupBy (c: c.space) (claimsOf (readable raw)));

  # For other checks that report numbers against the table, such as coverage:
  # `place` and `blockSentence` say where a number sits.
  place = raw: space: from: to: let
    table = readable raw;
  in
    placement table (claimsOf table) space from to;

  inherit blockSentence;
}
