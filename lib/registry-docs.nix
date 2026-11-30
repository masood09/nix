# The generated half of `docs/service-registry.org`.
#
# `modules/shared/registry.nix` is the allocation table: it is where a port, a
# service id or a domain prefix is written. This module renders that table into
# Org-mode rows so the document is a view of the table instead of a second copy
# of it. Nothing here is evaluated by a host: rendering is a task someone runs
# (`just registry`), and `just test` compares the committed document against a
# fresh render so a forgotten regeneration fails a gate rather than shipping a
# stale table. (docs/adr/0001)
#
# Regions. Every generated block sits between a begin and an end marker:
#
#     # >>> generated: allocPorts >>>
#     ...generated rows...
#     # <<< generated: allocPorts <<<
#
# Only the lines between the markers are replaced, so the headings, commentary
# and policy prose a person writes between tables survive a regeneration
# byte-for-byte. A marker with no generator, or a generator with no marker, is
# reported rather than silently dropped.
{lib}: let
  helpers = import ./registry-helpers.nix {inherit lib;};

  beginMarker = name: "# >>> generated: ${name} >>>";
  endMarker = name: "# <<< generated: ${name} <<<";

  repeat = char: count: lib.concatStrings (lib.genList (_: char) count);
  padRight = width: text: text + repeat " " (width - builtins.stringLength text);
  padLeft = width: text: repeat " " (width - builtins.stringLength text) + text;

  # A note is a multi-line string in the table; an Org table row is one line. A
  # pipe is a cell separator, so a stray one is escaped instead of allowed to
  # break the row.
  cell = text:
    builtins.replaceStrings ["\n" "\r" "|"] [" " " " "\\|"] (lib.trim (lib.toString (
      if text == null
      then ""
      else text
    )));

  # An allocation the table deliberately leaves unset (`subdomain = null`, a
  # service with no listener) is a fact the document should show, not a gap.
  shown = value:
    if value == null
    then "none"
    else lib.toString value;

  sortNumbers = entries: builtins.sort (a: b: a.value < b.value || (a.value == b.value && a.path < b.path)) entries;

  sortLabels = entries: builtins.sort (a: b: shown a.value < shown b.value || (shown a.value == shown b.value && a.path < b.path)) entries;

  # slotRows: prefix -> entries -> [[cell]], with the slot path first so a reader can
  # go straight from a row to the line of Nix that allocates it.
  slotRows = prefix: entries: map (e: [(lib.removePrefix "${prefix}." e.path) (shown e.value) (cell e.note)]) entries;

  table = spec: let
    inherit (spec) heads;
    body = spec.rows;
    count = builtins.length heads;
    indices = lib.range 0 (count - 1);
    width = index: builtins.foldl' lib.max (builtins.stringLength (builtins.elemAt heads index).heading) (map (r: builtins.stringLength (builtins.elemAt r index)) body);
    widths = map width indices;
    pad = index: value:
      if (builtins.elemAt heads index).align == "right"
      then padLeft (builtins.elemAt widths index) value
      else padRight (builtins.elemAt widths index) value;
    renderRow = cells: "| " + lib.concatStringsSep " | " (map (index: pad index (builtins.elemAt cells index)) indices) + " |";
    separator = "|" + lib.concatStringsSep "+" (map (index: repeat "-" (builtins.elemAt widths index + 2)) indices) + "|";
  in
    [(renderRow (map (head: head.heading) heads)) separator] ++ map renderRow body;

  left = heading: {
    inherit heading;
    align = "left";
  };
  right = heading: {
    inherit heading;
    align = "right";
  };

  # sections: registry -> [{ name lines }] in the order they appear in the
  # document. The names are the contract with the markers in the Org file.
  sections = registry: let
    next = registry.next or {};
    # One region per table. `extra` is the generated prose a table needs beside
    # its rows, such as the line naming the next free number.
    numbered = spec: {
      inherit (spec) name;
      lines =
        table {
          heads = [(left spec.slot) (right spec.heading) (left "Why it is allocated")];
          inherit (spec) rows;
        }
        ++ (spec.extra or []);
    };
  in [
    (numbered {
      name = "humanUids";
      slot = "Name";
      heading = "UID";
      rows = map (e: [(lib.removeSuffix ".uid" (lib.removePrefix "humans." e.path)) (shown e.value) (cell e.note)]) (sortNumbers (helpers.humanUids registry));
      extra = ["" "Next available human UID: *${builtins.toString next.humanUid}*"];
    })
    (numbered {
      name = "serviceIds";
      slot = "Slot";
      heading = "UID = GID";
      rows = slotRows "services." (sortNumbers (helpers.allocIds registry));
      extra = ["" "Next available service UID/GID: *${builtins.toString next.serviceId}*"];
    })
    (numbered {
      name = "allocPorts";
      slot = "Slot";
      heading = "Port";
      rows = slotRows "" (sortNumbers (helpers.allocPorts registry));
      extra = ["" "Next available port in the 89xx block: *${builtins.toString next.port}*"];
    })
    (numbered {
      name = "reservations";
      slot = "Slot";
      heading = "Port";
      rows = slotRows "reservations." (sortNumbers (helpers.reservedPorts registry));
    })
    (numbered {
      name = "claimPorts";
      slot = "Slot";
      heading = "Port";
      rows = slotRows "claims." (sortNumbers (helpers.claimPorts registry));
    })
    (numbered {
      name = "claimGids";
      slot = "Slot";
      heading = "GID";
      rows = slotRows "groups." (sortNumbers (helpers.claimGids registry));
    })
    (numbered {
      name = "allocSubdomains";
      slot = "Slot";
      heading = "Label";
      rows = slotRows "services." (sortLabels (helpers.allocSubdomains registry));
    })
    (numbered {
      name = "claimSubdomains";
      slot = "Slot";
      heading = "Label";
      rows = slotRows "claims." (sortLabels (helpers.claimSubdomains registry));
    })
  ];

  region = section: [(beginMarker section.name)] ++ section.lines ++ [(endMarker section.name)];

  indexOf = needle: lines: let
    hits = builtins.filter (index: builtins.elemAt lines index == needle) (lib.range 0 (builtins.length lines - 1));
  in
    if hits == []
    then null
    else builtins.head hits;

  # Where a region is. `begin` is the line holding its begin marker, `end` the
  # offset from that line to the line holding its end marker. `null` on either
  # side means the region is not properly marked, which is a different failure
  # from being out of date. Counting the begin markers catches a region named
  # twice, which would otherwise make the first pair swallow the second.
  locate = name: lines: let
    begin = indexOf (beginMarker name) lines;
    occurrences =
      builtins.foldl' (n: line:
        if line == beginMarker name
        then n + 1
        else n)
      0
      lines;
    end =
      if begin == null
      then null
      else indexOf (endMarker name) (lib.sublist (begin + 1) (builtins.length lines) lines);
  in {inherit begin end occurrences;};

  # `found.end` counts from the begin marker, so it is also the number of body
  # lines between the markers.
  regionBody = found: lines: lib.sublist (found.begin + 1) found.end lines;

  splice = registry: text: let
    lines = lib.splitString "\n" text;
    # `lib.sublist` takes a count, not an end index: the tail starts at the line
    # holding the end marker, and runs to wherever the file does.
    replace = acc: section: let
      found = locate section.name acc;
    in
      if found.begin == null || found.end == null
      then acc
      else (lib.sublist 0 (found.begin + 1) acc) ++ section.lines ++ lib.sublist (found.begin + 1 + found.end) (builtins.length acc - (found.begin + 1 + found.end)) acc;
  in
    lib.foldl' replace lines (sections registry);

  drift = registry: text: let
    lines = lib.splitString "\n" text;
    # A region marked in the document under a name no generator produces (a typo,
    # or a table that was renamed here and not there) would otherwise pass: nothing
    # looks at it, and its rows quietly stay hand-written. The marker pattern here
    # matches names, so the placeholder example in the document is not one.
    names = map (section: section.name) (sections registry);
    markerPattern = "^# >>> generated: ([A-Za-z0-9]+) >>>$";
    marked = builtins.filter (line: builtins.match markerPattern line != null) lines;
    stray = builtins.filter (name: !builtins.elem name names) (map (line: builtins.head (builtins.match markerPattern line)) marked);
    # A row is a line. Comparing how many times each line appears catches a stale
    # row, a dropped row and a duplicated row, and names the row itself.
    countIn = needle: haystack:
      builtins.foldl' (n: line:
        if line == needle
        then n + 1
        else n)
      0
      haystack;
    report = section: let
      found = locate section.name lines;
      body = regionBody found lines;
    in
      if found.occurrences > 1
      then ["region '${section.name}': its begin marker appears ${builtins.toString found.occurrences} times, and a generated region must be marked once"]
      else if found.begin == null
      then ["region '${section.name}': the document has no begin marker, so its rows are hand-maintained"]
      else if found.end == null
      then ["region '${section.name}': its begin marker has no end marker, so the render cannot tell where the region stops"]
      else let
        rowLines = builtins.sort (a: b: a < b) (lib.unique (body ++ section.lines));
        disagree = builtins.filter (line: countIn line body != countIn line section.lines) rowLines;
      in
        if disagree == []
        then []
        else
          ["region '${section.name}' has drifted from modules/shared/registry.nix:"]
          ++ map
          (line: let
            inTable = countIn line section.lines;
            inDoc = countIn line body;
          in
            if inTable == 0
            then "  in the document, not in the table: ${line}"
            else if inDoc == 0
            then "  in the table, missing from the document: ${line}"
            else "  ${builtins.toString inTable} row(s) in the table, ${builtins.toString inDoc} in the document: ${line}")
          disagree;
  in
    (map (name: "region '${name}': the document marks it as generated, but no generator produces a region with that name") stray)
    ++ lib.concatMap report (sections registry);
in {
  inherit splice drift;
  render = registry: lib.concatStringsSep "\n" (lib.concatMap region (sections registry));
  file = registry: text: lib.concatStringsSep "\n" (splice registry text);
}
