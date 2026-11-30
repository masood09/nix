# PROTOTYPE (wayfinder #148), throwaway: shape (a), one central table.
#
# Plain data plus pure functions over it. Every host (and work-okta) can
# `import` this file; nothing here reads `config`, so it never recurses and
# costs nothing to evaluate. The fleet check and "next free" need no host eval.
{lib}: let
  # Blocks are data. `kind` says which number space a block draws from.
  blocks = {
    humanUid = {
      kind = "uid";
      from = 1000;
      to = 2999;
    };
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

  # One row per service identity. The key IS the identity, so the same
  # service on several hosts shares its numbers by construction.
  # `block = null` means "not drawn from a repo block" (an upstream default).
  identities = {
    masoodahmed = {
      uid = {
        number = 1000;
        block = "humanUid";
      };
    };

    # One port, one UID.
    actual = {
      uid = {
        number = 3019;
        block = "serviceUid";
      };
      ports = {
        http = {
          number = 8919;
          block = "appPort";
          note = "loopback behind Caddy";
        };
      };
    };

    # Several ports, one UID. Garage's ports are its upstream defaults.
    garage = {
      uid = {
        number = 3006;
        block = "serviceUid";
      };
      ports = {
        s3 = {
          number = 3900;
          block = null;
        };
        rpc = {
          number = 3901;
          block = null;
        };
        admin = {
          number = 3903;
          block = null;
          note = "also serves /metrics";
        };
      };
    };

    # Upstream default, nixpkgs module, no repo UID (system user).
    grafana = {
      ports = {
        http = {
          number = 3000;
          block = null;
        };
      };
    };

    # The two halves of the named exception below.
    headscale = {
      ports = {
        http = {
          number = 8080;
          block = null;
        };
        metrics = {
          number = 9091;
          block = null;
        };
      };
    };
    sabnzbd = {
      ports = {
        http = {
          number = 8080;
          block = null;
        };
      };
    };

    # A reservation is just an identity with nothing enabled anywhere.
    headscale-pending = {
      ports = {
        http = {
          number = 8917;
          block = "appPort";
          note = "reserved for headscale's move off 8080";
        };
      };
    };
  };

  # Named exceptions: a collision the check tolerates, with a reason.
  exceptions = {
    port-8080 = {
      kind = "port";
      number = 8080;
      identities = ["headscale" "sabnzbd"];
      why = "both upstream defaults on different hosts; headscale moves to 8917 in its own work";
    };
  };

  # ---- derived ------------------------------------------------------------

  # Every Allocation as one flat row. A UID allocation is also its GID.
  rows = lib.concatLists (lib.mapAttrsToList (id: v:
    lib.optional (v ? uid) {
      kind = "uid";
      identity = id;
      name = "uid";
      inherit (v.uid) number block;
    }
    ++ lib.mapAttrsToList (name: p: {
      kind = "port";
      identity = id;
      inherit name;
      inherit (p) number block;
    }) (v.ports or {}))
  identities);

  byNumber = lib.groupBy (r: "${r.kind}:${toString r.number}") rows;

  isExcepted = key: ids:
    lib.any (e: "${e.kind}:${toString e.number}" == key && lib.sort lib.lessThan e.identities == ids)
    (lib.attrValues exceptions);

  collisions = lib.filterAttrs (key: rs: let
    ids = lib.sort lib.lessThan (lib.unique (map (r: r.identity) rs));
  in
    lib.length ids > 1 && !isExcepted key ids)
  byNumber;

  outOfBlock = lib.filter (r:
    r.block
    != null
    && (let b = blocks.${r.block}; in b.kind != r.kind || r.number < b.from || r.number > b.to))
  rows;

  nextFree = lib.mapAttrs (_: b: let
    used = map (r: r.number) (lib.filter (r: r.kind == b.kind) rows);
  in
    lib.findFirst (n: !(lib.elem n used)) null (lib.range b.from b.to))
  blocks;
in {
  inherit blocks identities exceptions rows collisions outOfBlock nextFree;

  # What a per-host assertion would use: cheap, local, no cross-host read.
  assertions = [
    {
      assertion = collisions == {};
      message = "registry collisions: ${lib.concatStringsSep ", " (lib.attrNames collisions)}";
    }
    {
      assertion = outOfBlock == [];
      message = "allocations outside their block: ${toString (map (r: "${r.identity}.${r.name}") outOfBlock)}";
    }
  ];
}
