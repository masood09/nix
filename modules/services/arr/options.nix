# Option tree for the arr media stack. One `homelab.services.arr.enable` switch, matching
# every other service in this repo — see default.nix for how these translate into the
# nixflix flake input's own (foreign) option namespace, which is an implementation detail.
{lib, ...}: let
  # Jellyfin's LDAP Authentication plugin authenticates against Authentik's
  # embedded LDAP outpost, so this number is identity authentik's, not one of the
  # arr apps'.
  authentik = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "authentik";
in {
  options = {
    homelab = {
      services = {
        arr = {
          enable = lib.mkEnableOption "Arr media stack (Jellyfin/Sonarr/Radarr/Prowlarr/SABnzbd/qBittorrent/Seerr/Recyclarr)";

          mediaDir = lib.mkOption {
            type = lib.types.path;
            default = "/mnt/tank/media/library";
            description = "TRaSH-guide media library root.";
          };

          downloadsDir = lib.mkOption {
            type = lib.types.path;
            default = "/mnt/tank/media/downloads";
            description = ''
              TRaSH-guide downloads root. Must resolve to the same filesystem/dataset as
              mediaDir so completed downloads can be atomically moved (hardlinked/renamed)
              into the library instead of copied.
            '';
          };

          stateDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/arr";
            description = "Per-app config/state root; each app lands at \${stateDir}/<app>.";
          };

          jellyfin = {
            enable = lib.mkEnableOption "Jellyfin";

            hardwareAcceleration = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Enable Jellyfin hardware transcoding.";
            };

            hardwareAccelerationType = lib.mkOption {
              type = lib.types.enum [
                "vaapi"
                "nvenc"
              ];
              default = "vaapi";
              description = "Jellyfin hardware transcoding backend.";
            };

            ldap = {
              enable = lib.mkEnableOption "SSO via the LDAP Authentication plugin, against Authentik's embedded LDAP outpost";

              server = lib.mkOption {
                type = lib.types.str;
                description = "Authentik LDAP outpost hostname (no scheme/port — see the Jellyfin plugin's LdapServer field).";
                example = "ldap.authentik.example.com";
              };

              # Authentik's embedded outpost listens on its own `ldap` port,
              # not the standard 389.
              port = authentik.option lib.types.port;

              baseDn = lib.mkOption {
                type = lib.types.str;
                description = "LDAP provider's base DN, as configured in Authentik.";
                example = "dc=ldap,dc=example,dc=com";
              };

              bindDn = lib.mkOption {
                type = lib.types.str;
                description = "DN of the Authentik service account used to bind/search LDAP.";
                example = "cn=jellyfin-ldap-bind,ou=users,dc=ldap,dc=example,dc=com";
              };

              accessGroups = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [];
                description = "Authentik group names (relative to baseDn's ou=groups) allowed to log in.";
                example = ["kids" "parents" "homelab-admins"];
              };

              adminGroup = lib.mkOption {
                type = lib.types.str;
                description = "Authentik group name (relative to baseDn's ou=groups) granted Jellyfin admin rights.";
                example = "homelab-admins";
              };
            };
          };

          sonarr.enable = lib.mkEnableOption "Sonarr";
          radarr.enable = lib.mkEnableOption "Radarr";
          lidarr.enable = lib.mkEnableOption "Lidarr";
          aurral.enable = lib.mkEnableOption "Aurral music discovery, download and streaming, with Authentik sign-in";
          prowlarr.enable = lib.mkEnableOption "Prowlarr";
          flaresolverr.enable = lib.mkEnableOption "FlareSolverr Cloudflare-challenge proxy for Prowlarr (nixflix auto-creates the indexer proxy and `flaresolverr` tag)";
          sabnzbd.enable = lib.mkEnableOption "SABnzbd";
          seerr.enable = lib.mkEnableOption "Seerr (https://seerr.dev — media request/discovery manager for Jellyfin/Plex/Emby)";

          slskd = {
            enable = lib.mkEnableOption "slskd Soulseek client";
          };

          qbittorrent = {
            enable = lib.mkEnableOption "qBittorrent torrent client, confined to the nixflix WireGuard namespace";
          };

          recyclarr = {
            enable = lib.mkEnableOption "Recyclarr TRaSH-guide quality-profile/custom-format sync";

            radarrQuality = lib.mkOption {
              type = lib.types.enum ["4K" "1080p"];
              default = "4K";
              description = "Recyclarr's built-in Radarr quality-profile preset.";
            };

            sonarrQuality = lib.mkOption {
              type = lib.types.enum ["4K" "1080p"];
              default = "4K";
              description = "Recyclarr's built-in Sonarr quality-profile preset.";
            };
          };

          usenetProviders = lib.mkOption {
            type = lib.types.listOf lib.types.attrs;
            default = [];
            example = [
              {
                name = "provider-name";
                host = "news.provider.example";
                port = 563;
                ssl = true;
                connections = 20;
                retention = 3000;
                username._secret = "/run/secrets/arr/usenet-provider-username";
                password._secret = "/run/secrets/arr/usenet-provider-password";
              }
            ];
            description = "SABnzbd server definitions — passed straight through to nixflix.usenetClients.sabnzbd.settings.servers.";
          };

          indexers = lib.mkOption {
            type = lib.types.listOf lib.types.attrs;
            default = [];
            example = [
              {
                name = "indexer-name";
                apiKey._secret = "/run/secrets/arr/indexer-name-api-key";
              }
            ];
            description = "Prowlarr indexer definitions — passed straight through to nixflix.prowlarr.config.indexers.";
          };
        };
      };
    };
  };

  # Set wherever the module is imported: the option is read-only, so the number
  # only ever comes from the table.
  config = {
    homelab = {
      services = {
        arr = {
          jellyfin = {
            ldap = {
              port = authentik.entry.ports.ldap.number;
            };
          };
        };
      };
    };
  };
}
