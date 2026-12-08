# OpenCloud sub-module — systemd service ordering and permissions.
{
  config,
  lib,
  pkgs,
  ...
}: let
  homelabCfg = config.homelab;
  cfg = homelabCfg.services.opencloud;
  podmanEnabled = homelabCfg.services.podman.enable;

  proxySrc = ./config/proxy.yaml;
  cspSrc = ./config/csp.yaml;
  persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};
in {
  config = lib.mkIf (cfg.enable && podmanEnabled) {
    systemd = {
      services = {
        opencloud-permissions = {
          description = "Fix OpenCloud dataDir ownership/permissions";
          wantedBy = ["multi-user.target"];

          after =
            ["systemd-tmpfiles-setup.service" "local-fs.target"]
            ++ lib.optionals cfg.zfs.enable [
              "zfs-dataset-opencloud-root.service"
              "zfs-dataset-opencloud-etc.service"
              "zfs-dataset-opencloud-idm.service"
              "zfs-dataset-opencloud-nats.service"
              "zfs-dataset-opencloud-search.service"
              "zfs-dataset-opencloud-storage.service"
              "zfs-dataset-opencloud-storage-metadata.service"
              "zfs-dataset-opencloud-storage-ocm.service"
              "zfs-dataset-opencloud-storage-users.service"
            ];
          requires = lib.optionals cfg.zfs.enable [
            "zfs-dataset-opencloud-root.service"
            "zfs-dataset-opencloud-etc.service"
            "zfs-dataset-opencloud-idm.service"
            "zfs-dataset-opencloud-nats.service"
            "zfs-dataset-opencloud-search.service"
            "zfs-dataset-opencloud-storage.service"
            "zfs-dataset-opencloud-storage-metadata.service"
            "zfs-dataset-opencloud-storage-ocm.service"
            "zfs-dataset-opencloud-storage-users.service"
          ];

          serviceConfig = {
            Type = "oneshot";
            ExecStart = ''
              ${pkgs.coreutils}/bin/chown opencloud:opencloud \
                ${toString cfg.dataDir} \
                ${toString cfg.dataDir}/etc \
                ${toString cfg.dataDir}/idm \
                ${toString cfg.dataDir}/nats \
                ${toString cfg.dataDir}/search \
                ${toString cfg.dataDir}/storage \
                ${toString cfg.dataDir}/storage/metadata \
                ${toString cfg.dataDir}/storage/ocm \
                ${toString cfg.dataDir}/storage/users
            '';
          };
        };

        # coolwsd does not make a WOPI proof key of its own: with no
        # /etc/coolwsd/proof_key it logs "Could not open proof RSA key" and its
        # /hosting/discovery carries no <proof-key> element. OpenCloud reads that
        # element to verify the X-WOPI-Proof headers Collabora signs on every WOPI
        # request, and a failed verification answers 500, so a missing key means no
        # document opens. Upstream keeps the key in a named volume; keeping it as a host
        # file puts it on the persisted, restic-backed etc dataset, where it outlives
        # image upgrades instead of being regenerated at every container start the way
        # the old bash wrapper did.
        #
        # The container runs as the image's uid 1001 with no user-namespace remap, so the
        # key is a single host file owned by 1001 at 0400: readable by Collabora and by
        # root, and by no other user on this host. Hard dependency on purpose, since
        # Collabora would otherwise look healthy while every edit fails. Upstream
        # generates with `genrsa -traditional` (PKCS#1); plain genrsa writes PKCS#8,
        # which 26.04.6.2.1 loads just as well — checked on heartbeat, the discovery
        # modulus matched the mounted key and the file survived two container starts.
        opencloud-collabora-proof-key = {
          description = "Create the Collabora WOPI proof key in ${cfg.dataDir}/etc/coolwsd";
          wantedBy = ["multi-user.target"];

          after = [
            "opencloud-permissions.service"
            "zfs-dataset-opencloud-etc.service"
          ];

          requires = [
            "opencloud-permissions.service"
            "zfs-dataset-opencloud-etc.service"
          ];

          before = [
            "podman-opencloud-collabora.service"
          ];

          serviceConfig = {
            Type = "oneshot";
            UMask = "0077";
          };

          path = [pkgs.openssl];

          script = ''
            set -euo pipefail
            key=${cfg.dataDir}/etc/coolwsd/proof_key
            install -d -m 0750 -o 1001 -g 1001 ${cfg.dataDir}/etc/coolwsd

            # -s rather than -e, and write to a temp file then move: a key cut short
            # by a crash is non-empty but useless, and this way the file coolwsd reads
            # is always a complete one. Same shape as upstream's proof-key service.
            if [ ! -s "$key" ]; then
              openssl genrsa -out "$key.tmp" 4096
              chown 1001:1001 "$key.tmp"
              chmod 0400 "$key.tmp"
              mv "$key.tmp" "$key"
            fi

            # Re-applies ownership and mode after a restore from backup.
            chown 1001:1001 "$key"
            chmod 0400 "$key"
          '';
        };

        opencloud-sync-etc = {
          description = "Materialize OpenCloud proxy.yaml and csp.yaml into ${cfg.dataDir}/etc";
          wantedBy = ["multi-user.target"];

          after = [
            "opencloud-permissions.service"
            "zfs-dataset-opencloud-etc.service"
          ];

          before = [
            "podman-compose-opencloud-root.service"
            "podman-opencloud-opencloud.service"
          ];

          requires = [
            "opencloud-permissions.service"
            "zfs-dataset-opencloud-etc.service"
          ];

          serviceConfig = {
            Type = "oneshot";
          };

          script = ''
            set -euo pipefail
            install -d -m 0750 -o opencloud -g opencloud ${cfg.dataDir}/etc

            # install copies and sets perms atomically
            install -m 0600 -o opencloud -g opencloud ${proxySrc} ${cfg.dataDir}/etc/proxy.yaml
            install -m 0600 -o opencloud -g opencloud ${cspSrc} ${cfg.dataDir}/etc/csp.yaml
          '';
        };
      };

      tmpfiles = {
        rules = [
          "d ${toString cfg.dataDir} 0750 opencloud opencloud -"
          "d ${toString cfg.dataDir}/etc 0750 opencloud opencloud -"
          "d ${toString cfg.dataDir}/idm 0750 opencloud opencloud -"
          "d ${toString cfg.dataDir}/nats 0750 opencloud opencloud -"
          "d ${toString cfg.dataDir}/search 0750 opencloud opencloud -"
          "d ${toString cfg.dataDir}/storage 0750 opencloud opencloud -"
          "d ${toString cfg.dataDir}/storage/metadata 0750 opencloud opencloud -"
          "d ${toString cfg.dataDir}/storage/ocm 0750 opencloud opencloud -"
          "d ${toString cfg.dataDir}/storage/users 0750 opencloud opencloud -"
          "z ${toString cfg.dataDir} 0750 opencloud opencloud -"
          "z ${toString cfg.dataDir}/etc 0750 opencloud opencloud -"
          "z ${toString cfg.dataDir}/idm 0750 opencloud opencloud -"
          "z ${toString cfg.dataDir}/nats 0750 opencloud opencloud -"
          "z ${toString cfg.dataDir}/search 0750 opencloud opencloud -"
          "z ${toString cfg.dataDir}/storage 0750 opencloud opencloud -"
          "z ${toString cfg.dataDir}/storage/metadata 0750 opencloud opencloud -"
          "z ${toString cfg.dataDir}/storage/ocm 0750 opencloud opencloud -"
          "z ${toString cfg.dataDir}/storage/users 0750 opencloud opencloud -"
        ];
      };
    };

    environment = persistenceHelpers.mkPersistenceDirs {
      inherit homelabCfg;
      zfsEnable = cfg.zfs.enable;
      directories = [cfg.dataDir];
    };
  };
}
