# The fleet's hosts: the shared module lists, the builders, and the table of
# which host uses which builder. In one file so a host can be rebuilt with
# different extra wiring, which is how `just eval-diff` compares one host
# between two revisions.
#
# Every path here is relative to `lib/`, one level below the flake root, so they
# resolve inside the flake this file was imported from. A base revision's hosts
# therefore come from that revision's own tree: its machine directories, its
# modules, and its own stamp values.
{
  inputs,
  # The overlays flake.nix applies to hosts and packages alike.
  sharedOverlays,
  # Write a fixed revision stamp into every host instead of the flake's own.
  # `just eval-diff` sets this on both sides of a comparison; see
  # eval-diff-stamp.nix.
  pinStamp ? false,
}: let
  inherit (inputs) nix-darwin nixpkgs;

  # `inputs` always carries the flake itself, so the stamp below reads the same
  # `self` flake.nix would have used.
  inherit (inputs) self;

  # Shared module list for all NixOS machines (servers + desktops).
  sharedNixOSModules = [
    inputs.disko.nixosModules.disko
    inputs.sops-nix.nixosModules.sops
    inputs.home-manager.nixosModules.home-manager
    inputs.authentik-nix.nixosModules.default
    inputs.nixflix.nixosModules.default
    inputs.impermanence.nixosModules.impermanence
    # nixos-26.05 ships a native services.headplane module that collides with
    # the flake module below. Disable the native module so only the flake
    # module declares services.headplane.
    {disabledModules = ["services/networking/headplane.nix"];}
    inputs.headplane.nixosModules.headplane
    inputs.model-router.nixosModules.default
    inputs.stylix.nixosModules.stylix

    (import ./../nix/services/default.nix)

    {nixpkgs.overlays = sharedOverlays;}

    # Git revision of the flake this configuration was built from — a real
    # NixOS option, but nothing sets it by default. `self.rev` throws on a dirty
    # tree, hence the `or` fallback (per the option's own manpage example).
    # Paired with the commit timestamp below (no built-in NixOS equivalent) so
    # the fleet dashboard can show how stale a deployed config is without a live
    # git call from every host.
    #
    # Both are the flake's own values, so the same configuration hashes
    # differently at two revisions. `just eval-diff` swaps this module for
    # eval-diff-stamp.nix, which writes one fixed pair on both sides, leaving a
    # host's derivation free to differ only where the configuration differs.
    (
      if pinStamp
      then import ./eval-diff-stamp.nix
      else {
        system = {configurationRevision = self.shortRev or self.dirtyShortRev or "unknown";};
        homelab = {services = {alloy = {flakeCommitTimestamp = self.lastModified;};};};
      }
    )
  ];

  # Desktop-only modules. Kept out of sharedNixOSModules because the
  # niri-flake NixOS module unconditionally injects its HM module (with
  # a default niri package) into home-manager.sharedModules, and the
  # noctalia and zen-browser flake wrappers unconditionally pull
  # heavyweight desktop-shell/browser packages into every closure even
  # when the program is never enabled.
  desktopNixOSModules = [
    inputs.niri.nixosModules.niri
    {
      home-manager.sharedModules = [
        inputs.noctalia.homeModules.default
        inputs.zen-browser.homeModules.beta
      ];
    }
  ];

  # Each host's own modules go last, so a host can always set its own numbers
  # and settings over the shared ones.

  # NixOS configuration builder for servers.
  mkNixOSConfig = modules:
    nixpkgs.lib.nixosSystem {
      specialArgs = {inherit inputs outputs;};
      modules = sharedNixOSModules ++ modules;
    };

  # NixOS configuration builder for hosts tracking nixos-unstable. Same
  # shared modules as mkNixOSConfig, evaluated against nixpkgs-unstable.
  # Used only where an input requires unstable (Jovian on ixian).
  mkNixOSUnstableConfig = modules:
    inputs.nixpkgs-unstable.lib.nixosSystem {
      specialArgs = {inherit inputs outputs;};
      modules =
        sharedNixOSModules
        ++ [
          # nixos-unstable ships native modules that collide with the custom
          # ones in nix/services; keep the custom modules authoritative, as
          # with headplane above.
          {disabledModules = ["services/matrix/matrix-authentication-service.nix"];}
        ]
        ++ modules;
    };

  # NixOS configuration builder for desktops. Extends mkNixOSConfig
  # with niri, noctalia, and zen-browser flake modules that are too
  # heavy for servers.
  mkNixOSDesktopConfig = modules:
    nixpkgs.lib.nixosSystem {
      specialArgs = {inherit inputs outputs;};
      modules = sharedNixOSModules ++ desktopNixOSModules ++ modules;
    };

  # NixOS configuration builder for the installer ISO: a nixpkgs image with the
  # machine's key baked in, and none of the fleet's shared modules.
  mkNixISO = modules:
    nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = {inherit inputs outputs;};
      inherit modules;
    };

  # Shared nix-darwin configuration builder for macOS machines.
  # Zen browser HM module is included here (not in shared home.nix)
  # for the same reason it's in desktopNixOSModules: its flake wrapper
  # unconditionally pulls heavyweight packages into the closure.
  mkDarwinConfig = modules:
    nix-darwin.lib.darwinSystem {
      specialArgs = {inherit inputs outputs;};
      modules =
        [
          inputs.nix-homebrew.darwinModules.nix-homebrew
          inputs.home-manager.darwinModules.home-manager
          inputs.stylix.darwinModules.stylix

          {
            nixpkgs.overlays = sharedOverlays;
            home-manager.sharedModules = [inputs.zen-browser.homeModules.beta];
          }
        ]
        ++ modules;
    };

  # Every host, as its builder plus its own modules. Wiring rather than a set
  # of built configurations, so the fleet and a pinned comparison read this one
  # table. `just test` leaves nixiso out of the fleet: it is an image, not a
  # machine, and takes none of the shared modules.
  hosts = {
    accesscontrolsystem = {
      builder = mkNixOSConfig;
      modules = [./../machines/accesscontrolsystem];
    };
    caretaker = {
      builder = mkNixOSConfig;
      modules = [./../machines/caretaker];
    };
    commrelay = {
      builder = mkNixOSConfig;
      modules = [./../machines/commrelay];
    };
    guild = {
      builder = mkNixOSConfig;
      modules = [./../machines/guild];
    };
    heartbeat = {
      builder = mkNixOSConfig;
      modules = [./../machines/heartbeat];
    };
    mentat = {
      builder = mkNixOSConfig;
      modules = [./../machines/mentat];
    };
    meshcontrol = {
      builder = mkNixOSConfig;
      modules = [./../machines/meshcontrol];
    };
    watchfulsystem = {
      builder = mkNixOSConfig;
      modules = [./../machines/watchfulsystem];
    };

    # Desktops — use mkNixOSDesktopConfig for niri + noctalia modules
    sonic = {
      builder = mkNixOSDesktopConfig;
      modules = [./../machines/sonic];
    };
    usul = {
      builder = mkNixOSDesktopConfig;
      modules = [./../machines/usul];
    };

    # Steam console on nixos-unstable, required by Jovian.
    ixian = {
      builder = mkNixOSUnstableConfig;
      modules = [./../machines/ixian];
    };

    # Minimal NixOS installer ISO with SSH key baked in
    nixiso = {
      builder = mkNixISO;
      modules = [
        (nixpkgs + "/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix")
        ./../machines/nixiso
      ];
    };
  };

  # The macOS machine.
  darwinConfigurations = {
    "work-okta" = mkDarwinConfig [./../machines/work-okta];
  };

  # The NixOS hosts, evaluated. Named for the flake output it fills, because
  # modules read each host through it: `outputs.nixosConfigurations.heartbeat`
  # is how mentat reaches heartbeat's endpoints, and how the desktop programs
  # reach their LiteLLM gateway. Recursive on purpose — a rebuild must reach the
  # hosts of its own fleet, not the flake's deployed ones.
  nixosConfigurations = nixpkgs.lib.mapAttrs (_: host: host.builder host.modules) hosts;

  # What the builders pass as `specialArgs`. Only `nixosConfigurations` is read
  # out of it today; a host reading anything else out of it would have to be
  # added here, and would then be evaluated outside the fleet that reads it.
  outputs = {inherit darwinConfigurations nixosConfigurations;};
in {
  inherit darwinConfigurations nixosConfigurations;
}
