# Key Dependencies

Why each flake input and image pin is set up this way. `flake.nix`/`flake.lock` say what is pinned; this says what breaks if it changes.

**Binary-cache rule**: an input with its own binary cache (cachix, `cache.numtide.com`, any other) gets no `inputs.nixpkgs.follows` and is consumed via its own `packages`, not an overlay. Substituters and keys: `modules/nixos/default.nix`, and `_guild-cache.nix` beside it for guild's own cache.

- nixpkgs: `nixos-26.05`.
- nixpkgs-unstable: `nixos-unstable`. Followed by jovian, builds ixian (`mkNixOSUnstableConfig`), and supplies the packages stable lags on: `actual-server`, `immich`, `karakeep`, `lidarr`, `open-webui`, `seerr`, `llama-cpp-vulkan`, `searxng`, `mcp-grafana`, `ha-mcp`, `mcp-searxng`, `attic-server`.
- home-manager `release-26.05`; nix-darwin `nix-darwin-26.05`; stylix `release-26.05`.
- niri: `epireyn/niri-flake` (fork of `sodiboo/niri-flake`; declarative config + Stylix). In `mkNixOSDesktopConfig` only, keeping niri out of server closures. No `follows`: it must build on the fork's nixpkgs to hit `niri-epireyn.cachix.org` (covers 26.05).
- noctalia: `noctalia-dev/noctalia`, `cachix` branch (v5 shell; v4 on `legacy-v4`). HM module added in `mkNixOSDesktopConfig` via `home-manager.sharedModules`, not shared `home.nix`, since the wrapper always pulls the shell into the closure. No `follows`; builds come from `noctalia.cachix.org`.
- zen-browser: `0xc000022070/zen-browser-flake`. HM module in `desktopNixOSModules` and `mkDarwinConfig`, not shared `home.nix`, since the wrapper always pulls heavy browser/Qt packages.
- llm-agents (`numtide/llm-agents.nix`): AI coding CLIs (`claude-code`, `codex`, `opencode`, `qwen-code`), updated daily, prebuilt in `https://cache.numtide.com`. No `follows`: upstream builds only on its own `nixpkgs-unstable` and says following stable **will** break. Use `inputs.llm-agents.packages.<system>.<name>`, not `overlays.shared-nixpkgs` (builds on our nixpkgs; cache hits only when revisions match). Enabled per tool via `homelab.programs.ai_tools` (usul only).
- headplane: pinned `v0.8.2`; nixos-26.05's own `services.headplane` is `disabledModules`-ed in `flake.nix` so only the flake module declares the option.
- mcp-nixos (`utensils/mcp-nixos`): NixOS MCP server on mentat behind LiteLLM. From upstream's flake (default branch, pinned by `flake.lock`) since nixpkgs lags; no cache, so it follows `nixpkgs-unstable`, which upstream builds on.
- model-router (`masood09/model-router`): OpenAI-compatible proxy switching Strata sizes per request (`modules/services/model-router`). Follows nixpkgs (no cache); its NixOS module is in `sharedNixOSModules`, inert unless enabled. Built with Go 1.27: stable's default Go lacks a net/http fix.
- LiteLLM (`modules/services/litellm`, mentat): upstream `ghcr.io/berriai/litellm-non_root` under Podman, pinned by tag **and digest**, instead of the nixpkgs module (its Prisma has no query engine wired, so DB features download one at first start). Upstream cosign-signs images and rotated the key on 2026-10-23 after the October GHCR supply-chain incident: verify a new digest against the key from upstream commit `e82a3c6` before changing the pin (command in the `image` option's description). Track the LTS line (`v1.108.x` when written).
- authentik-nix: no `follows` on purpose (unsupported upstream; overriding misses the cache and OOMs the aarch64 SSO box).
- Others: disko, impermanence, sops-nix, nix-homebrew, nix-minecraft, betterfox.
