# Coverage: every number a host opens in the sources read here, or pins as a uid
# or gid, must be held by some Allocation. A pure function from (table, host
# facts) to failures; registry-facts.nix reads the facts from a host's config.
# Terms are defined in GLOSSARY.md.
#
# Read: firewall lists, OCI container `ports`, VPN namespace port mappings, users,
# groups and nixflix's globals. A number that shows up in none of those goes
# unseen, such as a loopback listener set only in a service's own settings, or a
# port given in a container's `extraOptions`. Caddy upstreams are not read.
# Passing does not show that every bound number is registered.
{
  lib,
  tableFile ? "lib/registry.nix",
}: let
  # ---- what the host binds --------------------------------------------------
  bind = optionPath: protocol: from: to: {inherit optionPath protocol from to;};

  firewallBindings = prefix: firewall:
    lib.concatMap (protocol: let
      name = lib.toUpper protocol;
      ports = "allowed${name}Ports";
      ranges = "allowed${name}PortRanges";
    in
      map (n: bind "${prefix}.${ports}" protocol n n) firewall.${ports}
      ++ map (r: bind "${prefix}.${ranges}" protocol r.from r.to) firewall.${ranges})
    ["tcp" "udp"];

  # The host side of an OCI `[ip:]host:container[/protocol]` mapping. A mapping
  # with no host port is published on a port picked at run time, so there is
  # nothing to hold. A form this cannot read is returned with no number, to fail.
  containerBinding = optionPath: mapping: let
    parts = lib.splitString "/" mapping;
    protocol =
      if lib.length parts > 1
      then lib.last parts
      else "tcp";
    # An IPv6 address is bracketed and full of colons: drop it first.
    address = lib.head parts;
    bracketed = builtins.match "\\[[^]]*]:(.*)" address;
    fields = lib.splitString ":" (
      if bracketed == null
      then address
      else lib.head bracketed
    );
    count = lib.length fields;
    hostField =
      if count == 1
      then ""
      else lib.elemAt fields (count - 2);
    numbers = builtins.match "([0-9]+)(-([0-9]+))?" hostField;
    from = lib.toIntBase10 (lib.head numbers);
    last = lib.elemAt numbers 2;
  in
    if hostField == "" && count <= 3
    then []
    else if numbers == null || count > 3
    then [(bind optionPath protocol null null // {inherit mapping;})]
    else [
      (bind optionPath protocol from (
        if last == null
        then from
        else lib.toIntBase10 last
      ))
    ];

  portBindings = facts:
    firewallBindings "networking.firewall" facts.firewall
    ++ lib.concatLists (lib.mapAttrsToList (name: firewallBindings "networking.firewall.interfaces.${name}") facts.firewall.interfaces)
    ++ lib.concatLists (lib.mapAttrsToList (name: container:
      lib.concatMap (containerBinding "virtualisation.oci-containers.containers.${name}.ports") container.ports)
    facts.containers)
    # `from` is the port on the host; `to` is inside the namespace.
    ++ lib.concatLists (lib.mapAttrsToList (name: namespace:
      lib.concatMap (m:
        map (protocol: bind "vpnNamespaces.${name}.portMappings" protocol m.from m.from) (
          if m.protocol == "both"
          then ["tcp" "udp"]
          else [m.protocol]
        ))
      namespace.portMappings)
    facts.vpnNamespaces);

  # Every uid and gid the host pins. An account that pins none is null: NixOS
  # picks its number at run time.
  idBindings = facts:
    lib.concatMap ({
      kind,
      accounts,
      field,
    }:
      lib.mapAttrsToList (name: account: {
        optionPath = "users.${kind}.${name}.${field}";
        inherit name field;
        number = account.${field};
      }) (lib.filterAttrs (_: account: account.${field} != null) accounts)) [
      {
        kind = "users";
        accounts = facts.users;
        field = "uid";
      }
      {
        kind = "groups";
        accounts = facts.groups;
        field = "gid";
      }
    ];

  # Numbers NixOS owns, which need no row: its `ids` number for that very name,
  # and the build users and group, `nixbld*`, numbered from `ids.uids.nixbld` up.
  # nixpkgs' ids.nix reserves the thousand numbers there for them.
  isNixosId = ids: binding: let
    firstBuildId = ids.uids.nixbld;
  in
    ids."${binding.field}s".${binding.name} or null
    == binding.number
    || (lib.hasPrefix "nixbld" binding.name && binding.number >= firstBuildId && binding.number <= firstBuildId + 1000);

  # ---- failures -------------------------------------------------------------

  describe = f:
    {
      unheld =
        if lib.isString f.number
        then "is not covered by any one Allocation"
        else "is held by no Allocation";
      protocol = "is opened for ${f.protocol or ""}, which its Allocation does not list";
      unreadable = "is a port mapping this check cannot read: ${f.mapping or ""}";
      nixflixDrift = "is nixflix's number, but the Registry has ${toString (f.row or null)}";
      pinRestored = "is pinned again, though the Registry records the pin as dropped";
    }.${
      f.kind
    };

  fix = f:
    {
      unheld = "add an Allocation to ${f.tableFile}, with a named exception if it must share a number.";
      protocol = "add ${f.protocol or ""} to the Allocation's protocols in ${f.tableFile}, or stop opening it.";
      unreadable = "write it as [ip:]host:container[/protocol].";
      nixflixDrift = "change the number in ${f.tableFile}, after checking which files need a chown.";
      pinRestored = "replace the exception in ${f.tableFile} with an Allocation, after checking which files need a chown.";
    }.${
      f.kind
    };
in rec {
  # Every number `facts` shows a host opening or pinning that `table` does not
  # hold, [] when it holds them all. `table` must already pass the table check.
  check = table: facts: let
    registry = import ./registry-check.nix {
      inherit lib tableFile;
      inherit (facts) ids;
    };

    portAllocations = lib.concatLists (lib.mapAttrsToList (identity: entry:
      lib.mapAttrsToList (role: p: {
        path = "${identity}.ports.${role}";
        from = p.range.from or p.number;
        to = p.range.to or p.number;
        inherit (p) protocols;
      }) (entry.ports or {}))
    table.identities);

    failure = {
      from,
      to ? from,
      claimants ? [],
      ...
    } @ attrs: let
      result =
        removeAttrs attrs ["from" "to"]
        // registry.place table attrs.space from to
        // {
          inherit (facts) host;
          inherit claimants tableFile;
          number =
            if from == to
            then from
            else "${toString from}-${toString to}";
        };
      subject =
        if result.number == null
        then "an entry"
        else "${toString result.number} (${result.space})";
      holders = lib.optionalString (result.claimants != []) " Claimed by: ${lib.concatStringsSep ", " result.claimants}.";
    in
      result // {message = "${tableFile}: ${result.host}: ${subject}, from ${result.optionPath}, ${describe result}.${holders}${registry.blockSentence result} Fix: ${fix result}";};

    # Membership, not attribution: any Allocation may hold the number. A range is
    # held only when one Allocation covers the whole of it. A failure about one
    # names the Allocations it touches without being held by them.
    judgePort = binding: let
      touching = lib.filter (a: a.from <= binding.to && binding.from <= a.to) portAllocations;
      holders = lib.filter (a: a.from <= binding.from && binding.to <= a.to) touching;
      port = {
        space = "ports";
        inherit (binding) optionPath from to;
      };
      paths = map (a: a.path);
    in
      if binding.from == null
      then [
        (failure (port
          // {
            kind = "unreadable";
            inherit (binding) mapping;
          }))
      ]
      else if holders == []
      then [
        (failure (port
          // {
            kind = "unheld";
            claimants = paths touching;
          }))
      ]
      else
        lib.optional (!(lib.any (a: lib.elem binding.protocol a.protocols) holders)) (failure (port
          // {
            kind = "protocol";
            inherit (binding) protocol;
            claimants = paths holders;
          }));

    droppedPins = lib.filterAttrs (_: e: e.kind == "droppedPin") table.exceptions;

    # The ID space is one: a number held as a uid is held as a gid too.
    heldIds = lib.concatMap (entry: map (half: entry.${half}.number) (lib.filter (half: entry ? ${half}) ["uid" "gid"])) (lib.attrValues table.identities);

    about = binding: {
      space = "ids";
      inherit (binding) optionPath;
      from = binding.number;
    };

    # A dropped pin that evaluates again is reported as that alone.
    judgeId = binding: let
      restored = lib.attrNames (lib.filterAttrs (_: e: e.identity == binding.name) droppedPins);
    in
      if restored != []
      then
        map (exception:
          failure (about binding
            // {
              kind = "pinRestored";
              inherit exception;
              claimants = ["exceptions.${exception}"];
            }))
        restored
      else
        lib.optional (!(isNixosId facts.ids binding || lib.elem binding.number heldIds))
        (failure (about binding // {kind = "unheld";}));

    # What the table says nixflix's number for `name` is, as {number, claimant},
    # or nothing. Only numbers copied from nixflix are compared: its `upstream`
    # rows, and a dropped pin's `intended`. A gid with no row of its own is the
    # uid's number.
    copiedFromNixflix = field: name: let
      entry = table.identities.${name} or {};
      half =
        if entry ? ${field}
        then field
        else "uid";
      rows = lib.optional (entry.${half}.origin or null == "upstream") {
        inherit (entry.${half}) number;
        claimant = "${name}.${half}";
      };
      pins = lib.mapAttrsToList (exception: e: {
        number = e.intended;
        claimant = "exceptions.${exception}";
      }) (lib.filterAttrs (_: e: e.identity == name) droppedPins);
    in
      rows ++ lib.optionals (field == "uid") pins;

    nixflixDrift = lib.optionals (facts.nixflix != null) (lib.concatMap (field:
      lib.concatLists (lib.mapAttrsToList (name: number:
        map (copy:
          failure {
            kind = "nixflixDrift";
            space = "ids";
            optionPath = "nixflix.globals.${field}s.${name}";
            from = number;
            row = copy.number;
            claimants = [copy.claimant];
          })
        (lib.filter (copy: copy.number != number) (copiedFromNixflix field name)))
      facts.nixflix."${field}s"))
    ["gid" "uid"]);
  in
    lib.unique (lib.concatMap judgePort (portBindings facts))
    ++ lib.concatMap judgeId (idBindings facts)
    ++ nixflixDrift;

  # What to report for the whole fleet, from every host's facts: null when there
  # is nothing. A malformed table is reported in place of coverage, which could
  # not read it without stopping the evaluation.
  fleet = table: hosts: let
    malformed = lib.filter (f: f.kind == "malformed") ((import ./registry-check.nix {
        inherit lib tableFile;
        # Shapes are judged from the table alone, so any host's `ids` will do.
        inherit (lib.head hosts) ids;
      }).check
      table);
    failures = lib.concatMap (check table) hosts;
    report = heading: found: "Registry coverage: ${heading}\n\n${lib.concatMapStrings (f: "${f.message}\n") found}";
  in
    if malformed != []
    then report "not judged, because the table is malformed" malformed
    else if failures != []
    then report "${toString (lib.length failures)} failure(s) across ${toString (lib.length hosts)} hosts" failures
    else null;
}
