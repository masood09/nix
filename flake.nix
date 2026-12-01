# Flake entry point — multi-machine homelab (NixOS + nix-darwin + home-manager).
{
  description = "Masood's NixOS Configuration";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
    # Unstable channel — used by inputs that require latest nixpkgs (e.g. noctalia)
    nixpkgs-unstable = {
      url = "github:nixos/nixpkgs/nixos-unstable";
    };

    # NixOS infrastructure
    impermanence = {
      url = "github:nix-community/impermanence";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # User environment
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # epireyn's fork of niri-flake keeps the module current and ships a cachix
    # cache (niri-epireyn.cachix.org) that covers nixos-26.05. No nixpkgs
    # `follows` — niri builds against the fork's own nixpkgs so it resolves from
    # that cache instead of compiling from source (sodiboo's cache only covers
    # unstable/25.05, so following our 26.05 nixpkgs missed the cache entirely).
    niri = {
      url = "github:epireyn/niri-flake";
    };
    stylix = {
      url = "github:nix-community/stylix/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # macOS
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-homebrew = {
      url = "github:zhaofengli-wip/nix-homebrew";
    };

    # Services
    # NOTE: do NOT set inputs.nixpkgs.follows here. authentik-nix builds
    # authentik (incl. the heavy Rust server + aws-lc-fips) against its own
    # pinned nixpkgs and publishes those artifacts to nix-community.cachix.org.
    # Overriding nixpkgs re-hashes the build → cache miss → compile from source
    # (which OOM/deadlocks the small aarch64 SSO box). Upstream explicitly does
    # not support the follows override.
    authentik-nix = {
      url = "github:nix-community/authentik-nix";
    };
    nix-minecraft = {
      url = "github:Infinidoge/nix-minecraft";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Declarative Servarr media stack (Jellyfin/Sonarr/Radarr/Prowlarr/Seerr/
    # SABnzbd/Recyclarr), wrapped by modules/services/arr. No dedicated binary
    # cache, so `follows` is safe (and is what upstream itself recommends). In
    # sharedNixOSModules like authentik-nix/headplane — available everywhere,
    # self-gated by homelab.services.arr.enable, only actually used on heartbeat.
    nixflix = {
      url = "github:kiriwalawren/nixflix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # The NixOS-native Headplane module collides with the flake module's
    # services.headplane namespace, so use only the upstream flake module.
    headplane = {
      url = "github:tale/headplane/v0.8.2";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # OpenAI-compatible proxy that switches Strata model sizes on demand.
    # No binary cache, so following nixpkgs costs nothing; its NixOS module
    # (services.model-router) is inert unless enabled.
    model-router = {
      url = "github:masood09/model-router";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # NixOS/Home Manager/nix-darwin option and package lookup for AI agents,
    # served on mentat behind LiteLLM's MCP gateway (machines/mentat/_mcp.nix).
    # From upstream's flake rather than nixpkgs, which lags (unstable 3.0.2,
    # stable 2.4); flake.lock pins it and the weekly lock update moves it.
    # No binary cache, and upstream builds against nixos-unstable, so it
    # follows ours rather than pulling a third nixpkgs.
    mcp-nixos = {
      url = "github:utensils/mcp-nixos";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Applications
    # AI coding CLIs (Claude Code, Codex, opencode, Qwen Code). Updated daily
    # and published to their own binary cache (https://cache.numtide.com), so no
    # nixpkgs `follows`: upstream only builds and tests against its own pinned
    # nixpkgs-unstable and warns that following a stable branch "will break
    # eventually", and following ours would re-hash the derivations → cache miss
    # → recompile on every `just up`. Consumed via
    # `inputs.llm-agents.packages.<system>.<name>` (NOT the `overlays.shared-nixpkgs`
    # overlay, which builds against our nixpkgs and only hits their cache when
    # our revision matches theirs).
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
    };
    # SteamOS-style Gaming Mode (Valve's gamescope fork, SDDM autologin with
    # relogin) for ixian only. Upstream only supports nixos-unstable, which
    # is why ixian is built from nixpkgs-unstable; imported in ixian's machine
    # config rather than sharedNixOSModules because the module installs an
    # overlay. No binary cache, so `follows` costs nothing.
    jovian = {
      url = "github:Jovian-Experiments/Jovian-NixOS";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        home-manager.follows = "home-manager";
      };
    };
    betterfox = {
      url = "github:yokoffing/Betterfox";
      flake = false;
    };
    # Matt Pocock's agent skills (SKILL.md trees). `flake = false`: it is a
    # plain source tree consumed as directories to link, never built, so it is
    # pinned like any other input and updated with
    # `nix flake update mattpocock-skills`. Consumed by
    # modules/home-manager/programs/_agent-skills.nix.
    mattpocock-skills = {
      url = "github:mattpocock/skills";
      flake = false;
    };
    # Noctalia desktop shell (v5). The `cachix` branch plus NO nixpkgs
    # `follows` lets us pull prebuilt binaries from noctalia.cachix.org
    # instead of compiling locally; the trade-off is a separate nixpkgs
    # pinned in flake.lock. (v4 lives on the `legacy-v4` branch.)
    noctalia = {
      url = "github:noctalia-dev/noctalia/cachix";
    };
    # Official Bambu Studio AppImage package; used by usul's desktop module.
    bambu-studio = {
      url = "github:TestkaJakub/bambu-studio-nix";
    };
  };

  outputs = {
    self,
    nixpkgs,
    nix-darwin,
    ...
  } @ inputs: let
    inherit (self) outputs;

    systems = [
      "x86_64-linux"
      "aarch64-darwin"
      "aarch64-linux"
    ];

    forAllSystems = nixpkgs.lib.genAttrs systems;

    # Applied to all NixOS, Darwin, and package builds
    sharedOverlays = [
      # llm-agents overlays intentionally omitted: `overlays.shared-nixpkgs`
      # rebuilds against our nixpkgs (cache miss). We consume the input's
      # prebuilt packages directly in the AI program modules so the builds match
      # the cache.numtide.com artifacts.
      inputs.headplane.overlays.default
      (import ./nix/overlays/default.nix)
      (import ./nix/overlays/darwin-setproctitle.nix)
    ];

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

      (import ./nix/services/default.nix)

      {nixpkgs.overlays = sharedOverlays;}

      # Git revision of the flake this configuration was built from — a
      # real NixOS option, but nothing sets it by default. `self.rev` throws
      # on a dirty tree, hence the `or` fallback (per the option's own
      # manpage example). Paired with the commit timestamp below (no
      # built-in NixOS equivalent) so the fleet dashboard can show how
      # stale a deployed config is without a live git call from every host.
      {
        system.configurationRevision = self.shortRev or self.dirtyShortRev or "unknown";
        homelab.services.alloy.flakeCommitTimestamp = self.lastModified;
      }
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

    # NixOS configuration builder for servers.
    mkNixOSConfig = path:
      nixpkgs.lib.nixosSystem {
        specialArgs = {inherit inputs outputs;};
        modules = sharedNixOSModules ++ [path];
      };

    # NixOS configuration builder for hosts tracking nixos-unstable. Same
    # shared modules as mkNixOSConfig, evaluated against nixpkgs-unstable.
    # Used only where an input requires unstable (Jovian on ixian).
    mkNixOSUnstableConfig = path:
      inputs.nixpkgs-unstable.lib.nixosSystem {
        specialArgs = {inherit inputs outputs;};
        modules =
          sharedNixOSModules
          ++ [
            # nixos-unstable ships native modules that collide with the custom
            # ones in nix/services; keep the custom modules authoritative, as
            # with headplane above.
            {disabledModules = ["services/matrix/matrix-authentication-service.nix"];}
            path
          ];
      };

    # NixOS configuration builder for desktops. Extends mkNixOSConfig
    # with niri, noctalia, and zen-browser flake modules that are too
    # heavy for servers.
    mkNixOSDesktopConfig = path:
      nixpkgs.lib.nixosSystem {
        specialArgs = {inherit inputs outputs;};
        modules = sharedNixOSModules ++ desktopNixOSModules ++ [path];
      };

    # Shared nix-darwin configuration builder for macOS machines.
    # Zen browser HM module is included here (not in shared home.nix)
    # for the same reason it's in desktopNixOSModules: its flake wrapper
    # unconditionally pulls heavyweight browser packages into the closure.
    mkDarwinConfig = path:
      nix-darwin.lib.darwinSystem {
        specialArgs = {inherit inputs outputs;};
        modules = [
          inputs.nix-homebrew.darwinModules.nix-homebrew
          inputs.home-manager.darwinModules.home-manager
          inputs.stylix.darwinModules.stylix

          {
            nixpkgs.overlays = sharedOverlays;
            home-manager.sharedModules = [inputs.zen-browser.homeModules.beta];
          }

          path
        ];
      };
  in {
    formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.alejandra);

    # The fleet Registry (lib/registry.nix), for everything that reads it without
    # evaluating a host. `registry` adds `derived`; `registryListing` is the text
    # of docs/service-registry.org. NixOS's `ids` list comes from stable nixpkgs;
    # each host's assertion checks against its own.
    lib = let
      inherit (nixpkgs) lib;
      args = {
        inherit lib;
        inherit ((import (nixpkgs + "/nixos/modules/misc/ids.nix") {inherit lib;}).config) ids;
      };
      table = import ./lib/registry.nix;
      check = import ./lib/registry-check.nix args;
    in {
      registry =
        table
        // {
          derived = {
            nextFree = check.nextFree table;
            claimants = check.claimants table;
          };
        };
      registryListing = (import ./lib/registry-listing.nix args).render table;
    };

    checks = forAllSystems (system: let
      pkgs = nixpkgs.legacyPackages.${system};
    in
      {
        # The Registry's fixture tests, table check and listing staleness check,
        # run by `just preflight`.
        registry-table = import ./lib/tests {
          inherit pkgs;
          inherit (outputs.lib) registry;
          listing = outputs.lib.registryListing;
        };
      }
      // nixpkgs.lib.optionalAttrs (system == "x86_64-linux") {
        # Coverage over every NixOS host, run by `just test`. The installer ISO
        # is not a host.
        registry = import ./lib/registry-fleet-check.nix {
          inherit pkgs;
          table = outputs.lib.registry;
          hosts = removeAttrs outputs.nixosConfigurations ["nixiso"];
        };
      });

    # Custom packages defined in nix/pkgs/ (auto-discovered)
    packages = forAllSystems (
      system: let
        pkgs = import nixpkgs {
          inherit system;
          overlays = sharedOverlays;
        };
      in
        import ./nix/pkgs {
          inherit pkgs;
          inherit (pkgs) lib;
        }
    );

    # macOS machines
    darwinConfigurations = {
      "work-okta" = mkDarwinConfig ./machines/work-okta;
    };

    # NixOS servers and desktops
    nixosConfigurations = {
      accesscontrolsystem = mkNixOSConfig ./machines/accesscontrolsystem;
      commrelay = mkNixOSConfig ./machines/commrelay;
      meshcontrol = mkNixOSConfig ./machines/meshcontrol;
      watchfulsystem = mkNixOSConfig ./machines/watchfulsystem;

      caretaker = mkNixOSConfig ./machines/caretaker;
      guild = mkNixOSConfig ./machines/guild;
      heartbeat = mkNixOSConfig ./machines/heartbeat;
      mentat = mkNixOSConfig ./machines/mentat;

      # Desktops — use mkNixOSDesktopConfig for niri + noctalia modules
      # Steam console on nixos-unstable, required by Jovian.
      ixian = mkNixOSUnstableConfig ./machines/ixian;
      usul = mkNixOSDesktopConfig ./machines/usul;
      sonic = mkNixOSDesktopConfig ./machines/sonic;

      # Minimal NixOS installer ISO with SSH key baked in
      nixiso = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs outputs;};
        modules = [
          (nixpkgs + "/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix")
          ./machines/nixiso
        ];
      };
    };
  };
}
