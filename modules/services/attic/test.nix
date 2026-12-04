# Starts Attic in a VM with the fleet's PostgreSQL module, so with the login rules
# guild has, and uses it as CI and the hosts do. Run by `just vm-test`.
{
  inputs,
  pkgs,
}: let
  inherit (pkgs) lib;

  # Stands in for an option of a fleet module the test leaves out.
  standIn = default:
    lib.mkOption {
      inherit default;
      type = lib.types.anything;
    };

  uploaded = pkgs.writeText "uploaded" "from the cache";
  refused = pkgs.writeText "refused" "not in the cache";
  hashOf = path: builtins.substring 0 32 (baseNameOf path);
in
  pkgs.testers.runNixOSTest {
    name = "attic";

    node = {
      specialArgs = {inherit inputs;};
    };

    nodes = {
      machine = {config, ...}: {
        imports = [
          ./.
          ../postgresql
        ];

        options = {
          environment = {
            persistence = standIn {};
          };
          homelab = {
            impermanence = standIn false;
            isRootZFS = standIn false;
            zfs = {
              datasets = standIn {};
            };
            services = {
              alloy = {
                enable = standIn false;
              };
              caddy = {
                enable = standIn true;
              };
            };
          };
        };

        config = {
          homelab = {
            services = {
              attic = {
                enable = true;
                environmentFile = pkgs.runCommand "attic.env" {} ''
                  key=$(${lib.getExe pkgs.openssl} genrsa -traditional 4096 | base64 -w0)
                  echo "ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64=$key" > $out
                '';
              };
              postgresql = {
                enable = true;
              };
            };
          };

          networking = {
            domain = "test";
            hosts = {
              "127.0.0.1" = ["cache.test"];
            };
          };

          # The VM has no certificate, so Caddy serves plain HTTP.
          services = {
            atticd = {
              settings = {
                api-endpoint = lib.mkForce "http://cache.test/";
              };
            };
            caddy = {
              enable = true;
              virtualHosts = lib.mkForce {
                "http://cache.test" = {
                  extraConfig = "reverse_proxy http://127.0.0.1:${toString config.homelab.services.attic.listenPort}";
                };
              };
            };
          };

          nix = {
            enable = true;
            settings = {
              experimental-features = ["nix-command"];
              substituters = lib.mkForce [];
            };
          };

          environment = {
            systemPackages = [pkgs.attic-client];
          };

          virtualisation = {
            additionalPaths = [uploaded refused];
            memorySize = 2048;
          };
        };
      };
    };

    testScript = ''
      machine.wait_for_unit("atticd.service")
      machine.wait_until_succeeds("curl --fail --silent http://cache.test/", timeout=60)

      with subtest("upload with a token"):
          token = machine.succeed(
              "atticd-atticadm make-token --sub test --validity '1 hour'"
              " --create-cache fleet --pull fleet --push fleet"
          ).strip()
          machine.succeed(f"attic login test http://cache.test {token}")
          machine.succeed("attic cache create fleet --public")
          machine.succeed("attic push fleet ${uploaded}")

      with subtest("download without a token, with a valid signature"):
          key = machine.succeed("attic cache info fleet 2>&1 | grep --only-matching 'fleet:.*'").strip()
          machine.succeed(
              "nix copy --from http://cache.test/fleet --to /tmp/store"
              f" --option trusted-public-keys '{key}' ${uploaded}"
          )
          machine.succeed("grep 'from the cache' /tmp/store${uploaded}")

      with subtest("refuse an upload without a token"):
          machine.succeed("rm -r /root/.config/attic")
          machine.succeed("attic login test http://cache.test")
          machine.fail("attic push fleet ${refused}")
          machine.fail("curl --fail --silent http://cache.test/fleet/${hashOf refused}.narinfo")
    '';
  }
