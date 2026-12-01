# The slice of one NixOS host's config that coverage (registry-coverage.nix)
# judges, in the shape its fixtures build by hand.
config: {
  host = config.networking.hostName;

  firewall = {
    inherit
      (config.networking.firewall)
      allowedTCPPorts
      allowedUDPPorts
      allowedTCPPortRanges
      allowedUDPPortRanges
      interfaces
      ;
  };

  inherit (config.virtualisation.oci-containers) containers;

  # A disabled namespace maps nothing.
  vpnNamespaces = builtins.listToAttrs (builtins.concatMap (name: let
    value = config.vpnNamespaces.${name};
  in
    if value.enable
    then [{inherit name value;}]
    else [])
  (builtins.attrNames (config.vpnNamespaces or {})));

  inherit (config.users) users groups;

  ids = {
    inherit (config.ids) uids gids;
  };

  nixflix = config.nixflix.globals or null;
}
