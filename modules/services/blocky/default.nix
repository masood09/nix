# Blocky — DNS proxy with ad/tracker blocking, custom upstream resolvers,
# and optional Prometheus metrics. Listens on configurable addresses/ports.
{
  config,
  lib,
  ...
}: let
  homelabCfg = config.homelab;
  blockyCfg = homelabCfg.services.blocky;

  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "blocky";

  dnsPort = registry.entry.ports.dns.number;

  portFromListen = v:
    if builtins.isInt v
    then v
    else let
      m = builtins.match ".*:([0-9]+)$" v;
    in
      if m == null
      then lib.toInt v
      else lib.toInt (builtins.elemAt m 0);

  dnsPorts =
    lib.unique (map portFromListen blockyCfg.dnsListen);

  portText =
    if dnsPorts == []
    then "nothing"
    else lib.concatMapStringsSep ", " toString dnsPorts;
in {
  imports = [
    ./alloy.nix
    ./options.nix
    ./unbound.nix
  ];

  config = lib.mkMerge [
    # Checked whatever Blocky is doing on this host, the way
    # lib/registry-option-check.nix judges a disabled service's options too. See
    # ./options.nix for why dnsListen is not a Registry-backed option: this is the
    # only thing keeping an entry's port from moving blocky's listener and the
    # firewall ports derived from it.
    {
      assertions = [
        {
          assertion = dnsPorts == [dnsPort];
          message = ''
            homelab.services.blocky.dnsListen listens on ${portText}, not the port
            identity blocky's dns Allocation holds in lib/registry.nix (${
              toString dnsPort
            }). Keep every entry on that port, with or without an address; a host
            needing a different DNS port is a new identity.
          '';
        }
      ];
    }

    (lib.mkIf blockyCfg.enable {
      services = {
        blocky = {
          enable = true;

          settings = {
            ports = {
              dns = blockyCfg.dnsListen;

              http = lib.mkIf blockyCfg.metrics.enable "127.0.0.1:${toString blockyCfg.metrics.listenPort}";
            };

            upstreams = {
              groups = {
                default = blockyCfg.upstreamDefault;
              };
            };

            prometheus = {
              inherit (blockyCfg.metrics) enable;
            };

            blocking = {
              inherit (blockyCfg) denylists allowlists clientGroupsBlock;
            };
          };
        };
      };

      networking = {
        firewall = {
          allowedUDPPorts = lib.mkIf blockyCfg.openFirewall dnsPorts;
          allowedTCPPorts = lib.mkIf blockyCfg.openFirewall (
            dnsPorts
            ++ lib.optional (blockyCfg.metrics.enable && blockyCfg.metrics.openFirewall)
            blockyCfg.metrics.listenPort
          );
        };
      };
    })
  ];
}
