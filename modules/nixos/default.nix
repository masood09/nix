# Root NixOS module — shared by all NixOS machines.
# Imports every sub-module and the cross-platform homelab options
# (role, purpose, primaryUser, networking) from modules/shared/options.nix.
# NixOS-only options (hardware.isVM, primaryUser.userId) are defined here.
{
  config,
  inputs,
  lib,
  ...
}: let
  isDesktop = config.homelab.role == "desktop";
  # Identity masoodahmed owns the UID the fleet's default primary user gets. The
  # option stays a plain one rather than Registry-backed: a host whose primary
  # user is someone else defines its own, and sonic sets identity zainahmed's.
  table = import ../../lib/registry.nix;
in {
  imports = [
    ../shared/options.nix

    # System-level modules
    ./_auto-update.nix
    ./_boot.nix
    ./_disks.nix
    ./_gc.nix
    ./_guild-cache.nix
    ./_impermanence.nix
    ./_networking.nix
    ./_nixpkgs.nix
    ./_packages.nix
    ./_reboot-required-check.nix
    ./_registry.nix
    ./_remote-unlock.nix
    ./_security.nix
    ./_sops.nix
    ./_stylix.nix
    ./_users.nix

    # Desktop modules (gated on role == "desktop" internally)
    ./desktop

    # ZFS pool management
    ./zfs

    # Declarative service modules (each has its own enable flag)
    ./../services
  ];

  options = {
    homelab = {
      hardware = {
        isVM = lib.mkEnableOption "virtual machine mode (disables bare-metal-only services)";
      };

      # NixOS-only: macOS picks the UID of the account on a Darwin host, so
      # the shared schema must not declare it.
      primaryUser = {
        userId = lib.mkOption {
          default = table.identities.masoodahmed.uid.number;
          type = lib.types.int;
          description = ''
            User ID of the user
          '';
        };
      };
    };
  };

  config = {
    # Firmware updates — fwupd pulls from LVFS; run `fwupdmgr update` to apply.
    # Desktops only. The daemon never flashes anything on its own, so on a
    # headless server it bought nothing while dragging pango/cairo/X11 into the
    # runtime closure (~100 MiB) via its wrapGApps typelib/XDG wrapper args.
    # Servers get firmware updates on demand instead — see docs/firmware.org.
    # Also off on VMs, where there is no physical firmware to update.
    services = {
      fwupd = lib.mkIf (isDesktop && !config.homelab.hardware.isVM) {
        enable = true;
      };
    };

    time = {
      timeZone = "America/Toronto";
    };

    zramSwap = {
      enable = true;
    };

    # Core nix daemon settings. Automatic garbage collection lives in the
    # sibling `_gc.nix` module to keep the schedule isolated from cache config.
    nix = {
      # Resolve the `nixpkgs` flake ref to a GitHub revision rather than a
      # store path. Upstream's `nixpkgs.flake.setFlakeRegistry` pins it to
      # `cfg.source`, which drags the entire 196 MiB nixpkgs tree into every
      # closure just so `/etc/nix/registry.json` can name it. Overriding `to`
      # (upstream defines it with mkDefault) keeps `nix shell nixpkgs#foo`,
      # `nix-shell -p foo` and `<nixpkgs>` resolving to the exact revision the
      # system was built from, fetched on demand and cached, at zero closure
      # cost. `rev` comes from the flake input, so `just up` keeps the registry
      # and the system in lockstep automatically — never hardcode it.
      registry = {
        nixpkgs = {
          to = {
            type = "github";
            owner = "NixOS";
            repo = "nixpkgs";
            inherit (inputs.nixpkgs) rev;
          };
        };
      };

      settings = {
        experimental-features = [
          "nix-command"
          "flakes"
        ];
        auto-optimise-store = true;

        # Binary caches for faster builds
        substituters = [
          "https://cache.nixos.org/?priority=10"
          "https://nix-community.cachix.org"
          "https://niri-epireyn.cachix.org" # epireyn/niri-flake
          "https://cache.numtide.com" # numtide/llm-agents.nix (daily updates)
          "https://noctalia.cachix.org" # noctalia-dev/noctalia
        ];

        trusted-public-keys = [
          "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
          "niri-epireyn.cachix.org-1:tlVyFN7CtsDT+ZcLPS+ekFWeT1X6X4OqvWqbBMyIzFA="
          "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
          "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
        ];
      };
    };

    systemd = {
      settings = {
        # Shorter timeouts so failed services don't block boot/shutdown
        Manager = {
          DefaultTimeoutStartSec = "20s";
          DefaultTimeoutStopSec = "10s";
        };
      };
    };

    system = {
      # https://nixos.wiki/wiki/FAQ/When_do_I_update_stateVersion
      stateVersion = "25.11";
    };
  };
}
