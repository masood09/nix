# PROTOTYPE (wayfinder #148), throwaway: shape (b), per-module claims.
#
# Each module keeps its numbers in its own options.nix (as today) and, when
# enabled, publishes a claim under `homelab.allocations.<identity>`. A fleet
# check unions the claims from every host's evaluation.
#
# Trimmed stand-ins for the real modules, enough for lib.evalModules.
{lib}: let
  allocationType = lib.types.submodule {
    options = {
      uid = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.u16;
        default = null;
      };
      ports = lib.mkOption {
        type = lib.types.attrsOf lib.types.port;
        default = {};
      };
    };
  };

  # The schema every host imports.
  allocationsOption = {
    options = {
      homelab = {
        allocations = lib.mkOption {
          type = lib.types.attrsOf allocationType;
          default = {};
        };
      };
    };
  };

  # Helper so each stand-in module is one call.
  mkService = {
    id,
    uid ? null,
    ports,
  }: {config, ...}: let
    cfg = config.homelab.services.${id};
  in {
    options = {
      homelab = {
        services = {
          ${id} = {
            enable = lib.mkEnableOption id;
            # The number still lives here, in the module, as today.
            ports = lib.mkOption {
              type = lib.types.attrsOf lib.types.port;
              default = ports;
            };
            userId = lib.mkOption {
              type = lib.types.nullOr lib.types.ints.u16;
              default = uid;
            };
          };
        };
      };
    };
    # Gated on enable: a disabled module claims nothing. Ungated, every host
    # would carry every claim, which is shape (a) scattered over 25 files.
    config = lib.mkIf cfg.enable {
      homelab = {
        allocations = {
          ${id} = {
            uid = cfg.userId;
            inherit (cfg) ports;
          };
        };
      };
    };
  };
in {
  inherit allocationsOption;

  services = [
    (mkService {
      id = "actual";
      uid = 3019;
      ports = {http = 8919;};
    })
    (mkService {
      id = "garage";
      uid = 3006;
      ports = {
        s3 = 3900;
        rpc = 3901;
        admin = 3903;
      };
    })
    # Upstream default. Someone has to write this claim: the nixpkgs grafana
    # module won't, so our monitoring module must restate 3000 by hand.
    (mkService {
      id = "grafana";
      ports = {http = 3000;};
    })
    (mkService {
      id = "headscale";
      ports = {
        http = 8080;
        metrics = 9091;
      };
    })
    (mkService {
      id = "sabnzbd";
      ports = {http = 8080;};
    })
    # Exists in code, enabled on no host (like the 8917 reservation, or a
    # service between hosts). Its number is invisible to the fleet.
    (mkService {
      id = "headscale-pending";
      ports = {http = 8917;};
    })
  ];
}
