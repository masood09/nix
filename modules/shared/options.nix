# Cross-platform homelab options shared by NixOS and nix-darwin.
# Keep only schema here; platform-specific implementation stays in the
# NixOS and macOS module trees.
{
  config,
  lib,
  ...
}: let
  registryHelpers = import ../../lib/registry-helpers.nix {inherit lib;};
  registryTable = import ./registry.nix;
in {
  options = {
    homelab = {
      # The fleet allocation table (ports, service ids, gids, subdomains).
      #
      # Every option default that hands out a number reads its slot here, so a
      # number is written once and a collision is impossible by construction
      # rather than detected between hosts: one host's evaluation cannot see
      # another host's config. (docs/adr/0001)
      #
      # It is `internal`: machines read it, they do not set it. The assertion
      # below is what enforces that.
      registry = lib.mkOption {
        default = registryTable;
        internal = true;
        type = lib.types.raw;
        description = ''
          The fleet allocation table. Read modules/shared/registry.nix for what
          each slot means and why the number exists.
        '';
      };

      # The table's own consistency report: empty when it is self-consistent,
      # otherwise one message per problem, naming both paths that collide.
      #
      # A separate option rather than only an assertion because a `config`
      # assertion is checked when a system closure is built, while this can be
      # evaluated on its own. `just test` evaluates it; that is the fast gate.
      registryProblems = lib.mkOption {
        default = registryHelpers.problems registryTable;
        internal = true;
        readOnly = true;
        type = lib.types.listOf lib.types.str;
        description = ''
          Why the fleet allocation table is inconsistent. Evaluate this option to
          check the table without building a system closure.
        '';
      };

      role = lib.mkOption {
        default = "server";
        type = lib.types.enum ["desktop" "htpc" "server"];
        description = ''
          The role of this machine: server, desktop, or a lean HTPC console.
        '';
      };

      purpose = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Free-form description of the machine's purpose.";
      };

      networking = {
        hostName = lib.mkOption {
          type = lib.types.str;
          description = "The hostname of the machine.";
        };
      };

      primaryUser = {
        userId = lib.mkOption {
          default = registryTable.humans.masoodahmed.uid;
          type = lib.types.int;
          description = ''
            User ID of the user
          '';
        };

        userName = lib.mkOption {
          default = "masoodahmed";
          type = lib.types.str;
          description = ''
            Primary User of the system
          '';
        };

        sshPublicKeys = lib.mkOption {
          default = [
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAfTOXZ6W+DhUQcytGQ1ob+eFPQwbyiTB8wXnRSiYqpK"
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBv3kEMJd555u7Rb8ofRfC3K2k5v9qjnz9tsbxli9tp8 me@ahmedmasood.com"
          ];
          type = lib.types.listOf lib.types.str;
          description = ''
            Public SSH keys to be added to authorized keys and git allowed signers
          '';
        };

        wheel = lib.mkOption {
          default = true;
          type = lib.types.bool;
          description = "Whether the primary user should be in the wheel (sudo) group.";
        };
      };
    };
  };

  # The table is the allocator, so the table has to be consistent. These
  # assertions are the deployment-time half of the gate: `just test` evaluates
  # homelab.registryProblems directly, and an activation checks this.
  config.assertions = [
    {
      assertion = config.homelab.registryProblems == [];
      message = ''
        The fleet allocation table (modules/shared/registry.nix) is inconsistent:
        ${lib.concatStringsSep "\n" config.homelab.registryProblems}
      '';
    }
    {
      # A machine may still override a service option's port — a slot default is
      # only a default — but it must not bring its own copy of the table, which
      # would make every check above meaningless.
      assertion = config.homelab.registry == registryTable;
      message = ''
        homelab.registry is read-only. A machine must not set it: change the slot
        in modules/shared/registry.nix instead.
      '';
    }
  ];
}
