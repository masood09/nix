# Tailscale — mesh VPN client connecting to the self-hosted Headscale server.
# Auto-authenticates via sops-managed pre-auth key with --accept-routes.
{
  config,
  lib,
  pkgs,
  ...
}: let
  homelabCfg = config.homelab;
  cfg = homelabCfg.services.tailscale;

  persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};
  systemdHelpers = import ../../../lib/systemd-helpers.nix {inherit lib pkgs;};
  permSvc = systemdHelpers.mkPermissionService {
    name = "tailscale";
    inherit (cfg) dataDir;
    user = "root";
    group = "root";
    mainServices = ["tailscaled"];
    zfs = {
      inherit (cfg.zfs) enable;
      datasetServiceName = "zfs-dataset-tailscale";
    };
  };
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "tailscale";
  relayPort = registry.entry.ports.peerRelay.number;
in {
  imports = [
    ./options.nix
  ];

  config = lib.mkIf cfg.enable {
    homelab = {
      zfs = {
        datasets = {
          tailscale = lib.mkIf cfg.zfs.enable {
            inherit (cfg.zfs) dataset properties;

            enable = true;
            mountpoint = cfg.dataDir;
            requiredBy = ["tailscaled.service"];
          };
        };
      };
    };

    services = {
      tailscale = {
        inherit (cfg) enable;

        authKeyFile = config.sops.secrets."tailscale/preauth-key".path;
        disableUpstreamLogging = true;

        # 0 lets tailscaled pick a free port.
        port =
          if cfg.randomPort
          then 0
          else registry.entry.ports.wireguard.number;

        extraUpFlags =
          [
            "--login-server=${cfg.loginServer}"
          ]
          ++ lib.optionals cfg.acceptRoutes [
            "--accept-routes"
          ];

        # Up flags only apply at first login; `tailscale set` pins these on every
        # start so already-joined nodes match the config. An empty port turns the
        # relay off.
        extraSetFlags = [
          "--accept-routes=${lib.boolToString cfg.acceptRoutes}"
          "--relay-server-port=${lib.optionalString cfg.peerRelay (toString relayPort)}"
        ];
      };
    };

    networking = {
      firewall = {
        allowedUDPPorts = lib.optionals cfg.peerRelay [relayPort];
      };
    };

    inherit (permSvc) systemd;

    environment = persistenceHelpers.mkPersistenceDirs {
      inherit homelabCfg;
      zfsEnable = cfg.zfs.enable;
      directories = [cfg.dataDir];
    };
  };
}
