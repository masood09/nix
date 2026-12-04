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

    # The hosts, built by lib/fleet.nix: the shared module lists, the builders,
    # and the table of which host uses which builder. `pinStamp` writes a fixed
    # revision stamp into every host in place of this flake's own, which is how
    # `just eval-diff` makes two revisions comparable (lib/eval-diff-stamp.nix).
    # It pins every host rather than only the one being compared: hosts read each
    # other through `outputs.nixosConfigurations` (machines/mentat/_mcp.nix reads
    # heartbeat's, modules/home-manager/programs/_pi.nix reads whichever host its
    # gateway is on), and a read that reaches a derivation would carry that host's
    # own stamp into the comparison. Pinning the whole fleet keeps the comparison
    # from depending on which values hosts happen to read.
    fleetFor = pinStamp:
      import ./lib/fleet.nix {
        inherit inputs pinStamp;
        inherit sharedOverlays;
      };

    # The hosts as lib/fleet.nix builds them, and the same hosts again with a
    # fixed revision stamp written into every one of them. `just eval-diff`
    # compares a host between two revisions through `pinnedHosts`.
    fleet = fleetFor false;
    pinnedFleet = (fleetFor true).nixosConfigurations;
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

        # The revision stamp pin `just eval-diff` compares through, run by
        # `just test`: the pinned hosts carry one stamp, and none of them still
        # carries its own revision. Only option values are read, so no host's
        # derivation is forced here.
        revision-stamp = import ./lib/revision-stamp-check.nix {
          inherit pkgs;
          hosts = removeAttrs outputs.nixosConfigurations ["nixiso"];
          pinned = removeAttrs outputs.pinnedHosts ["nixiso"];
        };

        # The hosts for CI to build, run by `just test`: all there, revision
        # fixed, without llama-cpp's model files. Also whether every NixOS host is set up
        # to download from guild's binary cache.
        ci-hosts = import ./lib/ci-hosts-check.nix {
          inherit pkgs;
          inherit (outputs) ciHosts;
          hosts = removeAttrs outputs.nixosConfigurations ["nixiso"];
        };

        # Starts Attic in a VM and uses it, run by `just vm-test`.
        attic = import ./modules/services/attic/test.nix {
          inherit inputs pkgs;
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
    inherit (fleet) darwinConfigurations;

    # NixOS servers, desktops and the installer ISO
    inherit (fleet) nixosConfigurations;

    # The same hosts with one fixed revision stamp written into every one of
    # them (lib/eval-diff-stamp.nix). Read through this, two revisions are the
    # same configuration or a different one, with nothing left to subtract
    # afterwards: it is how `just eval-diff` answers whether a host changed at
    # all. Nothing else a revision carries reaches a derivation — checked on a
    # stable host and on ixian, which hash identically across a docs-only commit
    # once these two values are fixed.
    pinnedHosts = pinnedFleet;

    # The NixOS hosts for CI to build, not to deploy: `pinnedHosts`, so that the
    # revision alone changes no host, with placeholders for llama-cpp's models, so
    # that heartbeat builds without downloading them.
    ciHosts = nixpkgs.lib.mapAttrs (_: host:
      host.extendModules {
        modules = [{homelab = {services = {llama-cpp = {placeholderModels = true;};};};}];
      })
    (removeAttrs pinnedFleet ["nixiso"]);
  };
}
