# Renders a Registry table as the Org listing at docs/service-registry.org. Pure:
# the listing comes from the table and NixOS's `ids` list, with no host config.
# The arguments are those of registry-check.nix, which supplies next free.
{
  lib,
  ids,
  tableFile ? "lib/registry.nix",
}: let
  check = import ./registry-check.nix {inherit lib ids tableFile;};

  # ---- Org ------------------------------------------------------------------

  # `stringLength` counts bytes; these dashes are one column wide.
  width = s: lib.stringLength (lib.replaceStrings ["—" "–"] ["-" "-"] s);

  pad = to: s: s + lib.strings.replicate (to - width s) " ";

  cell = lib.replaceStrings ["|" "\n"] ["\\vert{}" " "];

  orgTable = header: rows: let
    cells = map (map cell) rows;
    widths = lib.imap0 (i: title:
      lib.foldl' lib.max (width title) (map (row: width (lib.elemAt row i)) cells))
    header;
    line = row: "| ${lib.concatStringsSep " | " (lib.zipListsWith pad widths row)} |\n";
    rule = "|${lib.concatMapStringsSep "+" (w: lib.strings.replicate (w + 2) "-") widths}|\n";
  in
    line header + rule + lib.concatMapStrings line cells;

  # ---- rows -----------------------------------------------------------------

  inBlock = number: block: number >= block.from && number <= block.to;

  # An upstream number sitting where the repo's own numbers or the system's go.
  originOf = table: space: numbered: let
    touches = range: lib.any (n: n.from <= range.to && n.to >= range.from) numbered.spans;
    inside = lib.any (b: b.space == space && touches b) (lib.attrValues table.blocks);
    marks =
      lib.optional inside "in Block"
      ++ lib.optional (space == "ids" && touches table.dynamicRange) "in Dynamic range";
  in
    if numbered.origin == "upstream" && marks != []
    then "upstream (${lib.concatStringsSep ", " marks})"
    else numbered.origin;

  span = from: to: {inherit from to;};

  # One row per identity that has a uid or a gid, placed by its uid.
  idRows = table:
    lib.concatLists (lib.mapAttrsToList (identity: entry: let
      halves = lib.filter (half: entry ? ${half}) ["uid" "gid"];
      first = entry.${lib.head halves};
      number = half: lib.optionalString (entry ? ${half}) (toString entry.${half}.number);
      notes = lib.unique (lib.concatMap (half: lib.optional (entry.${half} ? note) entry.${half}.note) halves);
    in
      lib.optional (halves != []) {
        at = first.number;
        inherit identity;
        cells = [
          (number "uid")
          (number "gid")
          identity
          (originOf table "ids" {
            inherit (first) origin;
            spans = map (half: span entry.${half}.number entry.${half}.number) halves;
          })
          (lib.concatStringsSep "; " notes)
        ];
      })
    table.identities);

  portRows = table:
    lib.concatLists (lib.mapAttrsToList (identity: entry:
      lib.mapAttrsToList (role: p: let
        from = p.range.from or p.number;
        to = p.range.to or p.number;
      in {
        at = from;
        inherit identity;
        cells = [
          (
            if p ? range
            then "${toString from}-${toString to}"
            else toString from
          )
          identity
          role
          (lib.concatStringsSep ", " p.protocols)
          (originOf table "ports" {
            inherit (p) origin;
            spans = [(span from to)];
          })
          (p.note or "")
        ];
      }) (entry.ports or {}))
    table.identities);

  # ---- sections -------------------------------------------------------------

  # The Blocks of a space in number order, each followed by its next free number,
  # then the rows no Block holds.
  numberSpace = table: space: header: rows: let
    nextFree = check.nextFree table;
    blocks = lib.sort (a: b: a.value.from < b.value.from) (lib.filter (b: b.value.space == space) (lib.attrsToList table.blocks));
    ordered = lib.sort (a: b:
      if a.at != b.at
      then a.at < b.at
      else a.identity < b.identity)
    rows;
    tableOf = selected: orgTable header (map (r: r.cells) selected);
    section = {
      name,
      value,
    }: ''

      ** ${name} (${toString value.from}-${toString value.to})

      ${value.description}

      ${tableOf (lib.filter (r: inBlock r.at value) ordered)}
      ${
        if nextFree.${name} == null
        then "Next free: none, the Block is full"
        else "Next free: *${toString nextFree.${name}}*"
      }
    '';
    outside = lib.filter (r: !(lib.any (b: inBlock r.at b.value) blocks)) ordered;
  in
    lib.concatMapStrings section blocks
    + ''

      ** Outside every Block

      ${tableOf outside}'';

  collision = name: e: ''

    ** Collision: ${lib.removeSuffix "s" e.space} ${toString e.number}

    - Name: =${name}=
    - Identities: ${lib.concatStringsSep ", " (lib.sort lib.lessThan e.identities)}
    - Reason: ${e.reason}
    - Tracking: ${e.tracking}
  '';

  droppedPin = name: e: ''

    ** Dropped pin: ${e.identity} UID

    - Name: =${name}=
    - Intended: ${toString e.intended} (counted as taken)
    - Observed: ${lib.concatStringsSep "; " (lib.mapAttrsToList (host: seen: "${host} ${toString seen}") e.observed)}
    - Reason: ${e.reason}
    - Tracking: ${e.tracking}
  '';

  reservedId = name: e: ''

    ** Reserved id: ${e.identity} ${toString e.number}

    - Name: =${name}=
    - NixOS reserves it for: ${lib.concatStringsSep ", " (lib.sort lib.lessThan e.reservedFor)}
    - Reason: ${e.reason}
    - Tracking: ${e.tracking}
  '';

  # Collisions first, then dropped pins, then reserved ids.
  exceptions = table: let
    ofKind = kind: render: lib.concatStrings (lib.mapAttrsToList render (lib.filterAttrs (_: e: e.kind == kind) table.exceptions));
  in
    ofKind "collision" collision + ofKind "droppedPin" droppedPin + ofKind "reservedId" reservedId;
in {
  render = table:
    ''
      #+TITLE: Homelab Service Registry
      #+STARTUP: overview
      #+OPTIONS: toc:nil num:nil

      Generated from =${tableFile}= by =just registry=. *Do not edit this file*: change the table and regenerate it.

      * User and Group IDs

      An =assigned= UID's GID is the same number. NixOS's Dynamic range is ${toString table.dynamicRange.from}-${toString table.dynamicRange.to}.
    ''
    + numberSpace table "ids" ["UID" "GID" "Identity" "Origin" "Notes"] (idRows table)
    + ''

      * Ports
    ''
    + numberSpace table "ports" ["Port" "Identity" "Role" "Protocol" "Origin" "Notes"] (portRows table)
    + ''

      * Named exceptions
    ''
    + exceptions table;
}
