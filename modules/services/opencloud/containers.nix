# OpenCloud sub-module — Podman OCI container definitions.
{
  config,
  lib,
  pkgs,
  ...
}: let
  homelabCfg = config.homelab;
  cfg = homelabCfg.services.opencloud;
  podmanEnabled = homelabCfg.services.podman.enable;

  collaboraWebDomain = "collabora.${cfg.webDomain}";

  # Upstream's isolated-thumbnails recipe caps the scratch space the decoder
  # gets. The generator keeps its cache in the server container (webdav owns
  # thumbnails/cache), so this one needs no storage of its own.
  thumbnailsPort = 9186;
  thumbnailsTmpfsSize = "256m";

  # Podman's own stop timeout is 10s (containers.conf), so `podman stop` in the
  # unit's ExecStop SIGKILLs the container well inside systemd's 120s allowance.
  # A SIGKILL while the embedded NATS JetStream is writing corrupts its state
  # (opencloud-eu/opencloud#2282), which is the likely cause of the September
  # crash loop. The server container is the one that holds that JetStream, so give
  # it the full 120s to shut down, and let systemd outlast podman rather than kill
  # the unit at the same moment podman would.
  podmanStopTimeout = 120;

  # Collabora's WOPI proof key, kept on the persisted etc dataset instead of a
  # container volume. The path has to match the one the proof-key unit in
  # systemd.nix generates it at.
  collaboraProofKey = "${cfg.dataDir}/etc/coolwsd/proof_key";

  # Each network gets a pinned bridge name and subnet, because netavark
  # (through 2.1.0, containers/netavark#1497) leaves an internal network's
  # `/run/sysctl.d/10-netavark-<bridge>.conf` (forwarding = 0) behind when the
  # network goes, and auto-named `podmanN` bridges are reused in creation order:
  # the app network could land on the decoder's old name and lose all outbound
  # traffic behind a healthy-looking firewall. The names keep the `podman`
  # prefix so the podman module's `podman+` firewall rule still opens aardvark's
  # DNS on them, and stay off `podmanN` so podman never hands them out itself.
  # The subnets sit far up podman's own 10.89.0.0/16 pool, clear of the low
  # /24s it allocates to unpinned networks.
  networks = {
    "opencloud_opencloud-net" = {
      interface = "podman-ocapp";
      subnet = "10.89.100.0/24";
      internal = false;
      sweep = true;
    };

    # Internal: the decoder gets no route off this network, so a bug in the
    # image parser cannot reach the fleet or the internet. The server container
    # is attached here too, which is what makes the webdav -> thumbnails hop
    # work without the generator joining opencloud_opencloud-net.
    "opencloud_thumbnails-net" = {
      interface = "podman-octhumb";
      subnet = "10.89.101.0/24";
      internal = true;
      sweep = false;
    };
  };

  mkNetworkService = name: net: let
    internalFlag = lib.boolToString net.internal;
    dropIn = "/run/sysctl.d/10-netavark-${net.interface}.conf";
  in {
    path = [pkgs.podman pkgs.jq];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # Absolute paths: systemd resolves a relative Exec* name through the
      # manager's own PATH, not the unit's `Environment=PATH` (all that `path`
      # writes), so a bare `podman` here failed every stop at 203/EXEC and left
      # the network behind. Only `script`, a shell that sees that PATH, may name
      # tools bare.
      ExecStop = "${pkgs.podman}/bin/podman network rm -f ${name}";
      # netavark leaves an internal network's drop-in behind on removal; take
      # it with the network so no forwarding value outlives its bridge.
      ExecStopPost = "${pkgs.coreutils}/bin/rm -f ${dropIn}";
    };

    script = ''
      ${lib.optionalString net.sweep ''
        # Drop any netavark sysctl drop-in whose bridge has no live network, so
        # a leaked forwarding = 0 cannot be re-applied to a later bridge by udev.
        # Runs in one unit only, ordered before the other network's, so it
        # cannot delete a drop-in netavark is writing for a bridge coming up.
        live=$(podman network ls --format '{{.NetworkInterface}}')
        for f in /run/sysctl.d/10-netavark-*.conf; do
          [ -e "$f" ] || continue
          bridge=''${f#/run/sysctl.d/10-netavark-}
          bridge=''${bridge%.conf}
          if ! printf '%s\n' "$live" | grep -qxF "$bridge"; then
            rm -f "$f"
          fi
        done
      ''}
      ${lib.optionalString (!net.internal) ''
        # An external bridge must forward, so a drop-in turning forwarding off
        # for this name is a leak: remove it, and repair the bridge if it is
        # already up with the value applied.
        if grep -qE 'forwarding *= *0' ${dropIn} 2>/dev/null; then
          rm -f ${dropIn}
        fi
        if [ -e /proc/sys/net/ipv4/conf/${net.interface}/forwarding ]; then
          echo 1 > /proc/sys/net/ipv4/conf/${net.interface}/forwarding
        fi
      ''}
      # Recreate a network left over from an earlier definition (an unpinned
      # name or subnet), which `inspect || create` alone would keep, and take
      # the old bridge's drop-in with it.
      if current=$(podman network inspect ${name} 2>/dev/null); then
        actual=$(printf '%s' "$current" | jq -r '.[0] | "\(.network_interface) \([.subnets[]?.subnet] | join(",")) \(.internal // false)"')
        if [ "$actual" = "${net.interface} ${net.subnet} ${internalFlag}" ]; then
          exit 0
        fi
        old=$(printf '%s' "$current" | jq -r '.[0].network_interface')
        podman network rm -f ${name}
        rm -f "/run/sysctl.d/10-netavark-$old.conf"
      fi

      podman network create ${lib.optionalString net.internal "--internal "}\
        --interface-name ${net.interface} \
        --subnet ${net.subnet} \
        ${name}
    '';

    # The sweeping unit goes first; see the sweep above.
    after = lib.optionals (!net.sweep) ["podman-network-opencloud_opencloud-net.service"];

    partOf = ["podman-compose-opencloud-root.target"];
    wantedBy = ["podman-compose-opencloud-root.target"];
  };
in {
  config = lib.mkIf (cfg.enable && podmanEnabled) {
    virtualisation = {
      oci-containers = {
        containers = {
          "opencloud-opencloud" = {
            # Both opencloud images keep one exact patch tag: webdav posts the
            # uploaded image to the generator below and both share the on-disk
            # layout. Changing the tag is not enough on its own: upstream allows
            # one Production major hop at a time, and each carries steps this
            # module does not do for it: a hand-applied `opencloud init --diff`
            # patch of opencloud.yaml and a forced reindex (`opencloud search
            # index --all-spaces --force-rescan`), because 9.x reads only the
            # versioned `search/bleve-v5` index it writes. Written out again in
            # docs/architecture.org.
            # renovate: datasource=docker depName=docker.io/opencloudeu/opencloud
            image = "docker.io/opencloudeu/opencloud:9.1.1";

            environment = {
              # The collaboration (WOPI) service is optional in 9.x: the runtime
              # registers it outside the default service set, so it only starts
              # when OC_ADD_RUN_SERVICES names it. Running it here rather than in
              # its own container is upstream's layout, and it is what makes the
              # storage-users data server reachable: the service reaches it on
              # loopback, and the proxy serves WOPI on the main domain under
              # /wopi and /collaboration (services/proxy default route table).
              "COLLABORATION_APP_ADDR" = "https://${collaboraWebDomain}";
              "COLLABORATION_APP_ICON" = "https://${collaboraWebDomain}/favicon.ico";
              "COLLABORATION_APP_INSECURE" = "true";
              "COLLABORATION_APP_NAME" = "CollaboraOnline";
              "COLLABORATION_APP_PRODUCT" = "Collabora";
              "COLLABORATION_CS3API_DATAGATEWAY_INSECURE" = "true";
              "COLLABORATION_WOPI_SRC" = "https://${cfg.webDomain}";
              "COLLABORA_DOMAIN" = collaboraWebDomain;
              "FRONTEND_APP_HANDLER_SECURE_VIEW_APP_ADDR" = "eu.opencloud.api.collaboration";
              "FRONTEND_ARCHIVER_MAX_SIZE" = "10000000000";
              "FRONTEND_CHECK_FOR_UPDATES" = "false";
              "GATEWAY_GRPC_ADDR" = "0.0.0.0:9142";
              "GRAPH_ASSIGN_DEFAULT_USER_ROLE" = "false";
              "GRAPH_AVAILABLE_ROLES" = "b1e2218d-eef8-4d4c-b82d-0f1a1b48f3b5,a8d5fe5e-96e3-418d-825b-534dbdf22b99,fb6c3e19-e378-47e5-b277-9732f9de6e21,58c63c02-1d89-4572-916a-870abc5a1b7d,2d00ce52-1fc2-4dbc-8b95-a73b73395f5a,1c996275-f1c9-4e71-abdf-a42f6495e960,312c0871-5ef7-4b3a-85b6-0e4074c64049,aa97fe03-7980-45ac-9e50-b325749fd7e6";
              "GRAPH_USERNAME_MATCH" = "none";
              "IDM_CREATE_DEMO_USERS" = "false";
              "IDP_DOMAIN" = cfg.oidc.idpDomain;
              "NATS_NATS_HOST" = "0.0.0.0";
              "OC_ADD_RUN_SERVICES" = "notifications,collaboration";
              "OC_DEFAULT_LANGUAGE" = "en";
              # The generator is compiled into the same binary, but webdav posts the
              # image to the thumbnails container below, so a second copy in here would
              # only duplicate it. Upstream's compose excludes it the same way.
              "OC_EXCLUDE_RUN_SERVICES" = "idp,thumbnails";
              "OC_INSECURE" = "true";
              "OC_LOG_COLOR" = "false";
              "OC_LOG_LEVEL" = cfg.logLevel;
              "OC_LOG_PRETTY" = "false";
              "OC_OIDC_ISSUER" = "https://${cfg.oidc.idpDomain}/application/o/opencloud/";
              "OC_PASSWORD_POLICY_DISABLED" = "false";
              "OC_PASSWORD_POLICY_MIN_CHARACTERS" = "8";
              "OC_PASSWORD_POLICY_MIN_DIGITS" = "1";
              "OC_PASSWORD_POLICY_MIN_LOWERCASE_CHARACTERS" = "1";
              "OC_PASSWORD_POLICY_MIN_SPECIAL_CHARACTERS" = "1";
              "OC_PASSWORD_POLICY_MIN_UPPERCASE_CHARACTERS" = "1";
              "OC_SHARING_PUBLIC_SHARE_MUST_HAVE_PASSWORD" = "true";
              "OC_SHARING_PUBLIC_WRITEABLE_SHARE_MUST_HAVE_PASSWORD" = "false";
              "OC_URL" = "https://${cfg.webDomain}";
              "OIDC_REDIRECT_URI" = "https://${cfg.webDomain}";
              "PROXY_AUTOPROVISION_ACCOUNTS" = "true";
              "PROXY_AUTOPROVISION_CLAIM_USERNAME" = "preferred_username";
              "PROXY_CSP_CONFIG_FILE_LOCATION" = "/etc/opencloud/csp.yaml";
              "PROXY_ENABLE_BASIC_AUTH" = "false";
              "PROXY_HTTP_ADDR" = "0.0.0.0:9200";
              "PROXY_OIDC_ACCESS_TOKEN_VERIFY_METHOD" = "none";
              "PROXY_OIDC_REWRITE_WELLKNOWN" = "true";
              "PROXY_OIDC_SKIP_VERIFICATION" = "false";
              "PROXY_ROLE_ASSIGNMENT_DRIVER" = "oidc";
              "PROXY_ROLE_ASSIGNMENT_OIDC_CLAIM" = "groups";
              "PROXY_TLS" = "false";
              "PROXY_USER_OIDC_CLAIM" = "preferred_username";
              # Default is 127.0.0.1:9186, i.e. a generator inside this
              # container. It is not: webdav sends no auth token to the
              # generator, so the network is the only thing standing between an
              # uploaded image and whatever the decoder can reach.
              "WEBDAV_THUMBNAILS_GENERATOR_URL" = "http://thumbnails:${toString thumbnailsPort}";
              "WEB_OIDC_CLIENT_ID" = cfg.oidc.clientId;
              "WEB_OIDC_SCOPE" = "openid profile email groups offline_access";
              "PROXY_DEBUG_ADDR" = "0.0.0.0:9205";
            };

            environmentFiles = [
              config.sops.secrets."opencloud/opencloud/.env".path
            ];

            volumes = [
              "/var/lib/opencloud:/var/lib/opencloud:rw"
              "/var/lib/opencloud/etc:/etc/opencloud:rw"
            ];

            ports = [
              "127.0.0.1:${toString cfg.port}:9200/tcp"
              "127.0.0.1:${toString cfg.metrics.port}:9205/tcp"
            ];

            entrypoint = "/bin/bash";
            cmd = ["-c" "opencloud init || true; opencloud server"];
            user = "${toString cfg.userId}:${toString cfg.groupId}";
            log-driver = "journald";

            extraOptions = [
              "--network-alias=opencloud"
              "--network=opencloud_opencloud-net"
              # Second network, only to reach the generator, which is not
              # attached to opencloud_opencloud-net.
              "--network=opencloud_thumbnails-net"
              "--stop-timeout=${toString podmanStopTimeout}"
            ];
          };

          "opencloud-thumbnails" = {
            # Decoding uploaded images is the part of OpenCloud that parses
            # untrusted bytes, and upstream runs it sandboxed: read-only rootfs,
            # no capabilities, no new privileges, an internal-only network and no
            # published port. Same tag as the server container above.
            # renovate: datasource=docker depName=docker.io/opencloudeu/opencloud
            image = "docker.io/opencloudeu/opencloud:9.1.1";

            environment = {
              # Memory registry: the generator is reached by URL, so it must not
              # join the server's JetStream KV registry.
              "MICRO_REGISTRY" = "memory";
              "OC_LOG_COLOR" = "false";
              "OC_LOG_LEVEL" = cfg.logLevel;
              "OC_LOG_PRETTY" = "false";
              "THUMBNAILS_HTTP_ADDR" = "0.0.0.0:${toString thumbnailsPort}";
            };

            cmd = [
              "thumbnails"
              "server"
            ];

            user = "${toString cfg.userId}:${toString cfg.groupId}";
            log-driver = "journald";

            extraOptions = [
              "--network-alias=thumbnails"
              "--network=opencloud_thumbnails-net"
              "--read-only"
              "--tmpfs"
              "/tmp:size=${thumbnailsTmpfsSize}"
              "--cap-drop=ALL"
              "--security-opt=no-new-privileges"
            ];
          };

          "opencloud-collabora" = {
            # renovate: datasource=docker depName=docker.io/collabora/code
            image = "docker.io/collabora/code:26.04.6.2.1";

            environment = {
              DONT_GEN_SSL_CERT = "YES";
              # Setting aliasgroup1 makes 26.04.6 log one startup WRN naming the host
              # ("alias_groups: ignoring <host> ... of group #1, which has [...] already"
              # — the duplicate <host> entry is dropped, the group keeps the host). Checked
              # with a scratch container: unset, no warning; any value, one per
              # aliasgroupN. Expect the line, it is not a regression.
              "aliasgroup1" = "https://${cfg.webDomain}";
              extra_params = "--o:ssl.enable=false --o:ssl.ssl_verification=true --o:ssl.termination=true --o:welcome.enable=false --o:net.frame_ancestors=${cfg.webDomain} --o:net.lok_allow.host[14]=${cfg.webDomain} --o:home_mode.enable=false --o:logging.level=warning --o:logging.level_startup=warning";
            };

            environmentFiles = [
              config.sops.secrets."opencloud/collabora/.env".path
            ];

            ports = [
              "127.0.0.1:${toString cfg.collabora.port}:9980/tcp"
            ];

            log-driver = "journald";

            # No entrypoint, cmd or user override: the image runs coolwsd itself as
            # uid 1001 and its entrypoint already carries the sys_template_path,
            # child_root_path, file_server_root_path and cache_files.path settings the
            # old shell wrapper passed. This image ships no shell at all (/bin/sh and
            # /usr/bin/ls are both absent), so a wrapper is not available in principle.
            volumes = [
              # Where coolwsd reads its WOPI proof key from; the proof-key unit in
              # systemd.nix puts it there. Read-only, and coolwsd does not fall back to
              # making one: with the file missing it logs "Could not open proof RSA
              # key" and its /hosting/discovery carries no <proof-key> element. OpenCloud
              # reads that element to verify the X-WOPI-Proof headers Collabora signs,
              # and a failed verification answers 500, so a missing key is no editing.
              "${collaboraProofKey}:/etc/coolwsd/proof_key:ro"
            ];

            extraOptions = [
              "--network=opencloud_opencloud-net"
              "--network-alias=collabora"
              "--cap-add=MKNOD"
            ];
          };
        };
      };
    };

    systemd = {
      targets = {
        "podman-compose-opencloud-root" = {
          unitConfig = {
            Description = "Root target for OpenCloud.";
          };

          wantedBy = ["multi-user.target"];

          after = [
            "zfs-dataset-opencloud-root.service"
            "zfs-dataset-opencloud-etc.service"
            "zfs-dataset-opencloud-idm.service"
            "zfs-dataset-opencloud-nats.service"
            "zfs-dataset-opencloud-search.service"
            "zfs-dataset-opencloud-storage.service"
            "zfs-dataset-opencloud-storage-metadata.service"
            "zfs-dataset-opencloud-storage-ocm.service"
            "zfs-dataset-opencloud-storage-users.service"
            "opencloud-permissions.service"
            "opencloud-sync-etc.service"
          ];

          requires = [
            "zfs-dataset-opencloud-root.service"
            "zfs-dataset-opencloud-etc.service"
            "zfs-dataset-opencloud-idm.service"
            "zfs-dataset-opencloud-nats.service"
            "zfs-dataset-opencloud-search.service"
            "zfs-dataset-opencloud-storage.service"
            "zfs-dataset-opencloud-storage-metadata.service"
            "zfs-dataset-opencloud-storage-ocm.service"
            "zfs-dataset-opencloud-storage-users.service"
            "opencloud-permissions.service"
            "opencloud-sync-etc.service"
          ];
        };
      };

      services = {
        "podman-network-opencloud_opencloud-net" = mkNetworkService "opencloud_opencloud-net" networks."opencloud_opencloud-net";
        "podman-network-opencloud_thumbnails-net" = mkNetworkService "opencloud_thumbnails-net" networks."opencloud_thumbnails-net";

        "podman-opencloud-opencloud" = {
          serviceConfig = {
            # mkForce: the oci-containers module already sets 120s here, the
            # same as podman's, so this has to outrank it.
            TimeoutStopSec = lib.mkForce (podmanStopTimeout + 30);
          };

          after = [
            "podman-network-opencloud_opencloud-net.service"
            # Ordering only, no requires: the office suite and the decoder are up before
            # the file server starts, so the first document or preview does not race them,
            # but a broken Collabora must not keep the file server down.
            "podman-opencloud-collabora.service"
            "podman-opencloud-thumbnails.service"
            "zfs-dataset-opencloud-root.service"
            "zfs-dataset-opencloud-etc.service"
            "zfs-dataset-opencloud-idm.service"
            "zfs-dataset-opencloud-nats.service"
            "zfs-dataset-opencloud-search.service"
            "zfs-dataset-opencloud-storage.service"
            "zfs-dataset-opencloud-storage-metadata.service"
            "zfs-dataset-opencloud-storage-ocm.service"
            "zfs-dataset-opencloud-storage-users.service"
            "opencloud-permissions.service"
            "opencloud-sync-etc.service"
          ];

          requires = [
            "podman-network-opencloud_opencloud-net.service"
            "zfs-dataset-opencloud-root.service"
            "zfs-dataset-opencloud-etc.service"
            "zfs-dataset-opencloud-idm.service"
            "zfs-dataset-opencloud-nats.service"
            "zfs-dataset-opencloud-search.service"
            "zfs-dataset-opencloud-storage.service"
            "zfs-dataset-opencloud-storage-metadata.service"
            "zfs-dataset-opencloud-storage-ocm.service"
            "zfs-dataset-opencloud-storage-users.service"
            "opencloud-permissions.service"
            "opencloud-sync-etc.service"
          ];

          partOf = [
            "podman-compose-opencloud-root.target"
          ];

          wantedBy = [
            "podman-compose-opencloud-root.target"
          ];
        };

        "podman-opencloud-thumbnails" = {
          after = [
            "podman-network-opencloud_thumbnails-net.service"
          ];

          requires = [
            "podman-network-opencloud_thumbnails-net.service"
          ];

          partOf = [
            "podman-compose-opencloud-root.target"
          ];

          wantedBy = [
            "podman-compose-opencloud-root.target"
          ];
        };

        "podman-opencloud-collabora" = {
          # The server is ordered after this unit and fetches Collabora's WOPI
          # discovery once, at startup, through Caddy. The container reports
          # started seconds before coolwsd listens, so that fetch got a 502 on
          # every stack start. Holding the unit in ExecStartPost until discovery
          # answers delays the server until then. The unit has no start timeout
          # (TimeoutStartSec = 0), so the loop bounds itself, and gives up with
          # success: a slow Collabora must not be stopped for it.
          serviceConfig = {
            ExecStartPost = pkgs.writeShellScript "opencloud-collabora-wait-for-discovery" ''
              for _ in $(seq 1 60); do
                if ${pkgs.curl}/bin/curl -fs -o /dev/null \
                  http://127.0.0.1:${toString cfg.collabora.port}/hosting/discovery; then
                  exit 0
                fi
                sleep 1
              done
              echo "Collabora discovery not answering after 60s; starting OpenCloud anyway" >&2
            '';
          };

          after = [
            "podman-network-opencloud_opencloud-net.service"
            "opencloud-collabora-proof-key.service"
          ];

          requires = [
            "podman-network-opencloud_opencloud-net.service"
            "opencloud-collabora-proof-key.service"
          ];

          partOf = [
            "podman-compose-opencloud-root.target"
          ];

          wantedBy = [
            "podman-compose-opencloud-root.target"
          ];
        };
      };
    };
  };
}
