# The ports, uids and gids of one evaluated NixOS config, as plain data for
# eval-diff.sh to compare between two revisions.
#
# Collected: users and groups; firewall port lists; VPN namespace ports; OCI
# container ports, user, cmd, extraOptions and the environment variables named
# for a uid, gid, port or listen address; numeric owners of systemd services and
# tmpfiles entries; and numbers (also as "4242" or "host:4242" strings) under any
# homelab attribute whose name mentions a port, uid, gid or listen.
#
# NOT collected, so "no change" says nothing about them:
#   - a service's own settings or config text: upstream module options, Caddy
#     config, firewall rule text, unit commands and environment, generated files
#   - homelab attributes named otherwise, and any ending in Path or File
#   - values that fail to evaluate; they are listed as "<unevaluable>"
# A change that touches one of these has to be checked separately.
config: let
  inherit (builtins) attrNames concatMap concatStringsSep elemAt filter genList isAttrs isInt isList isString length listToAttrs mapAttrs match replaceStrings sort split stringLength substring tryEval;

  sorted = sort (a: b: toString a < toString b);

  lower = replaceStrings (letters "ABCDEFGHIJKLMNOPQRSTUVWXYZ") (letters "abcdefghijklmnopqrstuvwxyz");
  letters = s: genList (i: substring i 1 s) (stringLength s);

  # Matches loosely: an extra value costs nothing unless it changes.
  named = name: match ".*(port|uid|gid|userid|groupid|listen).*" (lower name) != null;

  # A bare number or range, or anything ending in :<number>, such as a URL.
  numberLike = s: match "[0-9]+([-:][0-9]+)*(/(tcp|udp))?|.*:[0-9]+(/.*)?" s != null;
  numericOwner = v: isInt v || (isString v && match ":?[0-9]+" v != null);

  filterAttrs = keep: attrs:
    listToAttrs (concatMap (name:
      if keep name attrs.${name}
      then [
        {
          inherit name;
          value = attrs.${name};
        }
      ]
      else []) (attrNames attrs));
  nonEmpty = filterAttrs (_: v: v != {});

  firewall = f: {
    tcp = sorted (f.allowedTCPPorts or []);
    udp = sorted (f.allowedUDPPorts or []);
    tcpRanges = f.allowedTCPPortRanges or [];
    udpRanges = f.allowedUDPPortRanges or [];
  };

  serviceOwners = s: let
    inherit (s) serviceConfig;
    owners = key: let
      value = serviceConfig.${key} or [];
    in
      filter numericOwner (
        if isList value
        then value
        else [value]
      );
  in
    filterAttrs (_: v: v != []) (listToAttrs (map (key: {
      name = key;
      value = owners key;
    }) ["User" "Group" "SupplementaryGroups"]));

  tmpfilesOwners = entry: filterAttrs (key: v: (key == "user" || key == "group") && numericOwner v) entry;

  # A tmpfiles.d line is: type path mode user group age argument.
  numericRule = rule: let
    fields = filter (f: isString f && f != "") (split "[ \t]+" rule);
    numericAt = i: length fields > i && numericOwner (elemAt fields i);
  in
    numericAt 3 || numericAt 4;

  walk = path: matched: value: let
    result = tryEval value;
    v = result.value;
    # Paths and files hold no numbers, and forcing one can abort the whole
    # eval: some default to a secret the host does not declare, which tryEval
    # cannot catch.
    child = name: item:
      if match ".*(Path|File)" name != null
      then []
      else walk (path ++ [name]) (matched || named name) item;
    found = item: [
      {
        name = concatStringsSep "." path;
        value = item;
      }
    ];
  in
    if !result.success
    then found "<unevaluable>"
    else if isAttrs v
    then
      # Packages are huge, self-referential attrsets.
      if v ? outPath || (v.type or null) == "derivation"
      then []
      else concatMap (name: child name v.${name}) (attrNames v)
    else if isList v
    then concatMap (i: walk (path ++ [(toString i)]) matched (elemAt v i)) (genList (i: i) (length v))
    else if matched && (isInt v || v == null || (isString v && numberLike v))
    then found v
    else [];
in {
  users =
    mapAttrs (_: u: {
      inherit (u) uid group;
      extraGroups = sorted u.extraGroups;
    })
    config.users.users;

  groups =
    mapAttrs (_: g: {
      inherit (g) gid;
      members = sorted g.members;
    })
    config.users.groups;

  firewall = {
    global = firewall config.networking.firewall;
    interfaces = mapAttrs (_: firewall) config.networking.firewall.interfaces;
  };

  containers =
    mapAttrs (_: c: {
      inherit (c) ports user cmd extraOptions;
      environment = filterAttrs (name: _: match ".*(uid|gid|port|listen).*" (lower name) != null) c.environment;
    })
    config.virtualisation.oci-containers.containers;

  vpnNamespaces =
    mapAttrs (_: n: {
      portMappings = n.portMappings or [];
      openVPNPorts = n.openVPNPorts or [];
    })
    (config.vpnNamespaces or {});

  systemdOwners = nonEmpty (mapAttrs (_: serviceOwners) config.systemd.services);

  tmpfilesOwners = {
    settings = nonEmpty (mapAttrs (_: paths:
      nonEmpty (mapAttrs (_: types: nonEmpty (mapAttrs (_: tmpfilesOwners) types)) paths))
    config.systemd.tmpfiles.settings);
    rules = sorted (filter numericRule config.systemd.tmpfiles.rules);
  };

  homelab = listToAttrs (walk ["homelab"] false (config.homelab or {}));
}
