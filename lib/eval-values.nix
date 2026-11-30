# The ports, uids and gids of one evaluated NixOS config, as plain data for
# eval-diff.sh to compare between two revisions.
#
# Not covered: ports that reach only a service's own settings or config text,
# such as an upstream module option or a Caddy upstream. They show up here only
# if a firewall list, a container or a homelab option also carries them.
config: let
  inherit (builtins) attrNames concatMap concatStringsSep filter isAttrs isInt isList length listToAttrs mapAttrs match sort tryEval;

  sorted = sort (a: b: toString a < toString b);

  firewall = f: {
    tcp = sorted (f.allowedTCPPorts or []);
    udp = sorted (f.allowedUDPPorts or []);
    tcpRanges = f.allowedTCPPortRanges or [];
    udpRanges = f.allowedUDPPortRanges or [];
  };

  # Every int or null under an attribute whose name mentions a port or an id.
  # It matches loosely: an extra value costs nothing unless it changes.
  named = name: match ".*([Pp]ort|[Uu]ser[Ii]d|[Gg]roup[Ii]d|[Uu]id|[Gg]id).*" name != null;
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
  in
    if !result.success
    then []
    else if isAttrs v
    then
      # Packages are huge, self-referential attrsets.
      if v ? outPath || (v.type or null) == "derivation"
      then []
      else concatMap (name: child name v.${name}) (attrNames v)
    else if isList v
    then concatMap (i: walk (path ++ [(toString i)]) matched (builtins.elemAt v i)) (builtins.genList (i: i) (length v))
    else if matched && (isInt v || v == null)
    then [
      {
        name = concatStringsSep "." path;
        value = v;
      }
    ]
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
      inherit (c) ports;
      environment = listToAttrs (map (name: {
        inherit name;
        value = c.environment.${name};
      }) (filter (name: match "PUID|PGID|(.*_)?PORT(_.*)?" name != null) (attrNames c.environment)));
    })
    config.virtualisation.oci-containers.containers;

  vpnPortMappings = mapAttrs (_: n: n.portMappings) (config.vpnNamespaces or {});

  homelab = listToAttrs (walk ["homelab"] false (config.homelab or {}));
}
