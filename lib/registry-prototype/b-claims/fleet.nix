# PROTOTYPE (wayfinder #148), throwaway: shape (b)'s fleet check.
#
# Stands in for checks.x86_64-linux reading every nixosConfigurations.*
# (~8 s / 1.2 GB on the real fleet, per #147). Blocks and exceptions have no
# module to live in, so they end up in a central policy file anyway.
{lib}: let
  m = import ./modules.nix {inherit lib;};

  mkHost = enabled:
    (lib.evalModules {
      modules =
        [m.allocationsOption]
        ++ m.services
        ++ [
          {
            homelab = {
              services = lib.genAttrs enabled (_: {enable = true;});
            };
          }
        ];
    }).config;

  hosts = {
    heartbeat = mkHost ["actual" "garage" "sabnzbd"];
    watchfulsystem = mkHost ["grafana"];
    meshcontrol = mkHost ["headscale"];
    # Same service on a second host, overridden by hand: (b) must also check
    # that one identity claims the same numbers everywhere.
    mentat =
      (lib.evalModules {
        modules =
          [m.allocationsOption]
          ++ m.services
          ++ [
            {
              homelab = {
                services = {
                  garage = {
                    enable = true;
                    ports = {
                      s3 = 3900;
                      rpc = 3901;
                      admin = 3904;
                    };
                  };
                };
              };
            }
          ];
      }).config;
  };

  # Central anyway: blocks and exceptions reference several modules at once.
  policy = {
    blocks = {
      serviceUid = {
        kind = "uid";
        from = 3000;
        to = 3999;
      };
      appPort = {
        kind = "port";
        from = 8900;
        to = 8999;
      };
    };
    exceptions = [
      {
        kind = "port";
        number = 8080;
        identities = ["headscale" "sabnzbd"];
      }
    ];
  };

  claims = lib.concatLists (lib.mapAttrsToList (host: cfg:
    lib.concatLists (lib.mapAttrsToList (id: a:
      lib.optional (a.uid != null) {
        inherit host;
        identity = id;
        kind = "uid";
        name = "uid";
        number = a.uid;
      }
      ++ lib.mapAttrsToList (name: number: {
        inherit host name number;
        identity = id;
        kind = "port";
      })
      a.ports)
    cfg.homelab.allocations))
  hosts);

  byNumber = lib.groupBy (c: "${c.kind}:${toString c.number}") claims;

  collisions = lib.filterAttrs (key: cs: let
    ids = lib.sort lib.lessThan (lib.unique (map (c: c.identity) cs));
  in
    lib.length ids
    > 1
    && !lib.any (e: "${e.kind}:${toString e.number}" == key && lib.sort lib.lessThan e.identities == ids) policy.exceptions)
  byNumber;

  # Extra rule (b) needs and (a) gets for free: one identity, one set of numbers.
  inconsistent = lib.filterAttrs (_: cs: lib.length (lib.unique (map (c: c.number) cs)) > 1) (
    lib.groupBy (c: "${c.identity}.${c.name}") claims
  );

  nextFree = lib.mapAttrs (_: b: let
    used = map (c: c.number) (lib.filter (c: c.kind == b.kind) claims);
  in
    lib.findFirst (n: !(lib.elem n used)) null (lib.range b.from b.to))
  policy.blocks;
in {
  claims = map (c: "${c.host}: ${c.identity}.${c.name} = ${toString c.number}") claims;
  collisions = lib.mapAttrs (_: cs: map (c: "${c.host}/${c.identity}") cs) collisions;
  inconsistent = lib.mapAttrs (_: cs: map (c: "${c.host}=${toString c.number}") cs) inconsistent;
  inherit nextFree;
}
