# Registry helpers — read the fleet allocation table (modules/shared/registry.nix)
# and turn it into flat lists that assertions can check.
#
# A number sits on a node under a role key: `services.actual.listen.port`,
# `services.garage.admin.port`, `services.actual.id`. The walk visits every node,
# reads the number keys it carries (`port`, `id`, `uid`, `gid`), and then recurses
# into everything else, so a service node holding both an `id` and a tree of
# ports contributes all of them. `subdomain` is read the same way: it is a label,
# not a number, and `null` on a node means "deliberately not published".
#
# The registry root mirrors the homelab option tree, so its namespaces are named
# here explicitly rather than guessed: rows under `boot`, `mcp`, `services` and
# `wakeProxy` are numbers this repo chooses; `claims` and `groups` are numbers in
# use that this repo does not choose; `reservations` are held back; `humans`
# carry human uids.
{lib}: let
  # Allocation namespaces: the option-tree names whose numbers this repo chooses.
  allocNamespaces = [
    "boot"
    "mcp"
    "services"
    "wakeProxy"
  ];

  numberKeys = [
    "port"
    "id"
    "uid"
    "gid"
  ];

  labelKeys = ["subdomain"];

  skipKeys =
    numberKeys
    ++ labelKeys
    ++ [
      "note"
      "managedBy"
    ];

  # An entry is one allocated value at one path. A null value is not an
  # allocation: `port = null` means "this service has no listener".
  #
  # `note` travels with the entry: the reason for a number is written beside it
  # in the table, and lib/registry-docs.nix renders that reason into the
  # document's rows rather than keeping a second copy of it in prose.
  entry = path: node: k: {
    path = lib.concatStringsSep "." (path ++ [k]);
    value = node.${k};
    managedBy = node.managedBy or "homelab";
    note = node.note or "";
  };

  entriesAt = path: node:
    builtins.filter (e: e.value != null) (
      map
      (k: entry path node k)
      (lib.filter (k: builtins.elem k numberKeys) (builtins.attrNames node))
      ++ map
      (k: entry path node k)
      (lib.filter (k: builtins.elem k labelKeys) (builtins.attrNames node))
    );

  walk = path: node:
    entriesAt path node
    ++ lib.flatten (
      map
      (k: walk (path ++ [k]) node.${k})
      (lib.filter
        (k: !(builtins.elem k skipKeys) && lib.isAttrs node.${k})
        (builtins.attrNames node))
    );

  entriesUnder = root: names:
    lib.flatten (
      map (n: walk [n] (root.${n} or {})) names
    );

  # duplicates: entries -> [{ value paths }] for every value used more than once.
  duplicates = entries: let
    grouped = lib.groupBy (e: builtins.toJSON e.value) entries;
  in
    lib.mapAttrsToList (_: es: {
      inherit (builtins.head es) value;
      paths = map (e: e.path) es;
    }) (lib.filterAttrs (_: es: builtins.length es > 1) grouped);

  allocEntries = registry: entriesUnder registry allocNamespaces;

  # collisions: a -> b -> [{ value paths }] for every entry of `a` whose value
  # also appears in `b`. The reported paths name both sides, so the message says
  # which allocation clashes with which claim.
  collisions = a: b: let
    grouped = lib.groupBy (e: builtins.toJSON e.value) b;
    pathsOfValue = lib.mapAttrs (_: es: map (e: e.path) es) grouped;
    hits = builtins.filter (x: builtins.hasAttr (builtins.toJSON x.value) pathsOfValue) a;
  in
    map
    (x: {
      inherit (x) value;
      paths = [x.path] ++ pathsOfValue.${builtins.toJSON x.value};
    })
    hits;

  # Number kinds are read out of the same walk by the key that carried them.
  byKind = kind: entries: builtins.filter (e: lib.hasSuffix ("." + kind) e.path) entries;

  claimEntries = registry:
    entriesUnder registry [
      "claims"
      "groups"
    ];
  reservedEntries = registry: entriesUnder registry ["reservations"];
  humanEntries = registry: entriesUnder registry ["humans"];

  allocPorts = registry: byKind "port" (allocEntries registry);
  allocIds = registry: byKind "id" (allocEntries registry);
  allocGids = registry: byKind "gid" (allocEntries registry);
  allocSubdomains = registry: byKind "subdomain" (allocEntries registry);

  claimPorts = registry: byKind "port" (claimEntries registry);
  claimGids = registry: byKind "gid" (claimEntries registry);
  claimSubdomains = registry: byKind "subdomain" (claimEntries registry);
  reservedPorts = registry: byKind "port" (reservedEntries registry);
  humanUids = registry: byKind "uid" (humanEntries registry);

  render = groups:
    lib.concatMapStrings
    (g: "  ${builtins.toJSON g.value}: ${lib.concatStringsSep ", " g.paths}\n")
    groups;

  # problems: registry -> [message], empty when the table is self-consistent.
  #
  # These are the checks the assertion module turns into config.assertions, and
  # what `just test` evaluates directly. They look only at the table, because no
  # single host evaluation can see another host's config. (docs/adr/0001)
  problems = registry: let
    ports = allocPorts registry;
    claims = claimPorts registry;
    reserved = reservedPorts registry;
    ids = allocIds registry;
    # Gids live in two places: this repo's own allocation, and the group the
    # nixflix arr stack brings (media).
    gids = allocGids registry ++ claimGids registry;
    uids = humanUids registry;
    subdomains = allocSubdomains registry;
    claimSubdomains' = claimSubdomains registry;
    allNumbers = ports ++ claims ++ reserved ++ ids ++ gids ++ uids;

    report = name: groups:
      if groups == []
      then []
      else ["${name}:\n${render groups}"];

    # nextFree: a `next` counter must not name a number already on the table,
    # otherwise the next service added silently reuses an allocation.
    nextFree = name: value: let
      hit =
        collisions [
          {
            inherit value;
            path = "next.${name}";
          }
        ]
        allNumbers;
    in
      if value == null
      then []
      else if hit == []
      then []
      else ["next.${name} = ${builtins.toJSON value} is already taken:\n${render hit}"];

    next = registry.next or {};
  in
    report "the same port is allocated twice" (duplicates ports)
    ++ report "an allocated port collides with a claim (a claim is an upstream or nixflix default we do not control, so the slot must move)" (collisions ports claims)
    ++ report "an allocated port collides with a reservation" (collisions ports reserved)
    ++ report "the same service id is allocated twice" (duplicates ids)
    ++ report "the same gid is allocated twice" (duplicates gids)
    ++ report "a service id collides with a human uid" (collisions ids uids)
    ++ report "two services share a subdomain" (duplicates subdomains)
    ++ report "a subdomain we chose is already a label a claim owns (the nixflix arr stack names its own vhosts)" (collisions subdomains claimSubdomains')
    ++ nextFree "port" (next.port or null)
    ++ nextFree "serviceId" (next.serviceId or null)
    ++ nextFree "humanUid" (next.humanUid or null);
in {
  inherit duplicates collisions problems;
  inherit allocPorts allocIds allocGids allocSubdomains;
  inherit claimPorts claimGids claimSubdomains reservedPorts humanUids;
}
