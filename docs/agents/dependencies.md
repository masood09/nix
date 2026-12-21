# Key Dependencies

Why each flake input and image pin is set up this way. `flake.nix`/`flake.lock` say what is pinned; this says what breaks if it changes.

**Binary-cache rule**: an input with its own binary cache (cachix, `cache.numtide.com`, any other) gets no `inputs.nixpkgs.follows` and is consumed via its own `packages`, not an overlay. Substituters and keys: `modules/nixos/default.nix`, and `_guild-cache.nix` beside it for guild's own cache.

- nixpkgs: `nixos-26.11`.
- nixpkgs-unstable: `nixos-unstable`. Followed by jovian, builds ixian (`mkNixOSUnstableConfig`), and supplies the packages stable lags on: `actual-server`, `aurral`, `immich`, `karakeep`, `open-webui`, `seerr`, `llama-cpp-vulkan`, `searxng`, `mcp-grafana`, `ha-mcp`, `mcp-searxng`, `attic-server`.
- home-manager `release-26.11`; nix-darwin `nix-darwin-26.11`; stylix `release-26.11`.
- niri: `epireyn/niri-flake` (fork of `sodiboo/niri-flake`; declarative config + Stylix). In `mkNixOSDesktopConfig` only, keeping niri out of server closures. No `follows`: it must build on the fork's nixpkgs to hit `niri-epireyn.cachix.org` (covers 26.11).
- noctalia: nixpkgs' own `programs.noctalia` (v5 shell, the ground-up rewrite of the Quickshell-based v4 line). Since 26.11 ships both the NixOS and HM modules, there is no input, no `follows` and no extra substituter: the shell and its dependencies resolve against `cache.nixos.org` and guild's cache, and Stylix's `targets.noctalia` themes it.
- zen-browser: `0xc000022070/zen-browser-flake`. HM module in `desktopNixOSModules` and `mkDarwinConfig`, not shared `home.nix`, since the wrapper always pulls heavy browser/Qt packages.
- llm-agents (`numtide/llm-agents.nix`): AI coding CLIs (`claude-code`, `codex`, `pi`, `hermes-desktop`), updated daily, prebuilt in `https://cache.numtide.com`. No `follows`: upstream builds only on its own `nixpkgs-unstable` and says following stable **will** break. Use `inputs.llm-agents.packages.<system>.<name>`, not `overlays.shared-nixpkgs` (builds on our nixpkgs; cache hits only when revisions match). Enabled per tool on usul only: the CLIs via `homelab.programs.ai_tools`, the desktop app via `homelab.programs.hermes-desktop`.
- headplane: pinned `v0.8.2`; nixos-26.11's own `services.headplane` is `disabledModules`-ed in `flake.nix` so only the flake module declares the option.
- matrix-authentication-service: 26.11 ships its own `services.matrix-authentication-service` module, and this repo has carried its own since before that. `lib/fleet.nix` disables the upstream one so a single module declares the namespace; moving to upstream's would mean re-porting the fleet's Matrix and Authentik wiring.
- mcp-nixos (`utensils/mcp-nixos`): NixOS MCP server on mentat behind LiteLLM. From upstream's flake (default branch, pinned by `flake.lock`) since nixpkgs lags; no cache, so it follows `nixpkgs-unstable`, which upstream builds on.
- model-router (`masood09/model-router`): OpenAI-compatible proxy switching Strata sizes per request (`modules/services/model-router`). Follows nixpkgs (no cache); its NixOS module is in `sharedNixOSModules`, inert unless enabled. Built with Go 1.27: stable's default Go lacks a net/http fix.
- LiteLLM (`modules/services/litellm`, mentat): upstream `ghcr.io/berriai/litellm-non_root` under Podman, pinned by tag **and digest**, instead of the nixpkgs module (its Prisma has no query engine wired, so DB features download one at first start). Upstream cosign-signs images and rotated the key on 2026-10-23 after the October GHCR supply-chain incident: verify a new digest against the key from upstream commit `e82a3c6` before changing the pin (command in the `image` option's description). Track the LTS line (`v1.108.x` when written).
- authentik-nix: no `follows` on purpose (unsupported upstream; overriding misses the cache and OOMs the aarch64 SSO box).
- Others: disko, impermanence, sops-nix, nix-homebrew, nix-minecraft, betterfox.

## Renovate Rules

`renovate.json` is read by the hosted Renovate bot. A rule it cannot read stops it opening pull requests for the whole repo, and the only signal is an "Action Required: Fix Renovate Configuration" issue days later (#281). `just test` runs the real Renovate from the locked nixpkgs over a copy of the tracked files in dry-run (`scripts/verify-renovate.sh`) and fails on a config error, printing the bot's own message. It needs the network, so it is not in preflight.

What the check does **not** judge: whether a proposed update is a good one, whether a cap should exist, or whether an image should be pinned by digest. Green means the bot can read the config; it does not approve any update. Generated files on Renovate's pull requests are `renovate-fixups.yml`'s job (#228), not this check's.

**`allowedVersions`**, in the order the locked nixpkgs' Renovate tries it (`workers/repository/process/lookup/filter.ts`):

1. A regular expression (`"/^26\\.04\\./"`) that parses: accepted. One that does not parse falls through to the next steps.
2. A version or range in the dependency's own versioning scheme.
3. An npm-semver range, as a fallback.
4. Anything else is a config error, raised at lookup time. Renovate's static validator does not see it.

Whether step 2 takes a range depends on the scheme's own `isValid`. In this repo:

- `docker` (every image pin: the `datasource=docker` comments): no ranges. A single tag (`26.04.6.2.1`) is valid. A range only gets through the npm-semver fallback, so it must itself be strict semver: `<=27.0.0` is accepted, but `<=26.04.6` and `<=26.04.2.1.1` are config errors (zero-padded parts and four-part versions are not semver).
- `semver` and `loose` (the `versioning=` pin comments) and `semver-coerced` (the `github-releases` default): no ranges either. A single version in the scheme's own form is valid; a range only gets through the npm-semver fallback.
- `github-actions` (workflow actions) and `npm` take ranges in their own syntax.

So a range cap on a date-versioned image such as Collabora (`26.04.x.y.z`) can only be written as a regular expression; an exact tag can be written plainly.

The check runs nixpkgs' Renovate, which is older than the one the hosted bot runs: a rule only the newer one rejects can still pass (`docs/agents/tech-debt.md`).

**Collabora cap, removed**: `renovate.json` capped `docker.io/collabora/code` at `<=26.04.2.1.1` because newer tags ship no shell and a bash entrypoint wrapper needed one. `77fb0a6f` deleted that wrapper, and the image's own entrypoint runs on shell-less tags, so `164c55a7` deleted the cap. Don't bring it back for the wrapper; a cap for a new reason goes in as a regex and gets a tech-debt entry.
