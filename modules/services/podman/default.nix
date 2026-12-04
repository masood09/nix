# Podman — rootless container runtime with auto-pruning.
# Used by services that run OCI containers (BabyBuddy, IT-Tools, etc.).
{
  config,
  lib,
  pkgs,
  ...
}: let
  homelabCfg = config.homelab;
  podmanCfg = homelabCfg.services.podman;

  dataDir = "/var/lib/containers";

  persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};
  systemdHelpers = import ../../../lib/systemd-helpers.nix {inherit lib pkgs;};
  permSvc = systemdHelpers.mkPermissionService {
    name = "podman";
    inherit dataDir;
    user = "root";
    group = "root";
    mainServices = ["podman"];
    zfs = {
      inherit (podmanCfg.zfs) enable;
      datasetServiceName = "zfs-dataset-podman";
    };
  };
in {
  imports = [
    ./options.nix
  ];

  config = lib.mkIf podmanCfg.enable {
    # ZFS dataset for dataDir
    homelab = {
      zfs = {
        datasets = {
          podman = lib.mkIf podmanCfg.zfs.enable {
            inherit (podmanCfg.zfs) dataset properties;

            enable = true;
            mountpoint = dataDir;

            requiredBy = [
              "podman.service"
            ];

            restic = {
              enable = false;
            };
          };
        };
      };
    };

    virtualisation = {
      podman = {
        enable = true;
        autoPrune = {
          enable = true;
        };
      };
    };

    inherit (permSvc) systemd;

    environment = persistenceHelpers.mkPersistenceDirs {
      inherit homelabCfg;
      zfsEnable = podmanCfg.zfs.enable;
      directories = [dataDir];
    };
  };
}
