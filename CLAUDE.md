# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Multi-machine homelab infrastructure using Nix Flakes. Manages 7 NixOS servers, 2 NixOS desktops, and 1 macOS machine with home-manager, sops-nix secrets, ZFS, and impermanence.

## Agent skills

### Issue tracker

Issues and specs live as GitHub issues in `masood09/nix`, operated with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary, one label per canonical role: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` at the repo root plus `docs/adr/`. See `docs/agents/domain.md`.

## Commands

```bash
just deploy                          # Deploy to current machine (runs preflight first)
just machine=heartbeat deploy        # Build and deploy on remote machine via SSH
just preflight                       # Check formatting + lint (no auto-fix)
just test                            # Full validation: every host eval, sops, lock drift
just up                              # Update flake.lock
just lint                            # Check with statix
just fmt                             # Format with alejandra
just gc                              # Garbage collect (default: 7d retention)
just gc age=30d                      # Garbage collect with custom retention
                                     # (automatic GC also runs Sun 06:00 with 14d retention — see modules/nixos/_gc.nix)
just repair                          # Verify and repair nix store
just build-iso                       # Build NixOS installer ISO
just sops-rotate                     # Rotate all sops keys (requires clean git)
just sops-update                     # Update sops key files (interactive)
```

## Deployment

After making config changes, stop at preflight (`just preflight`, or `nix fmt -- --check .` + `statix check .`). Do not run `just deploy`, `darwin-rebuild switch`, or `nixos-rebuild switch` — the user runs activation themselves so they can watch the output and decide when to apply. Only run a deploy command if the user explicitly asks.

## Commit Messages

Conventional Commits: `<type>(<scope>): <summary>` plus a detailed body.

- Types: `feat`, `fix`, `refactor`, `chore`, `docs`, `perf`, `test`.
- Scope is the product feature: a service (`litellm`, `headscale`), a shared module or helper (`disko`, `stylix`), or a machine (`heartbeat`, `work-okta`) for host-local changes.
- Imperative summary, 72 chars max, no trailing period. The body explains why the change exists and the constraint behind it, not what the diff shows.
- One commit per logical change; keep secrets, DNS records, and docs-only policy changes separate from service wiring.
- Committing is an agent action taken with permission: validate the change, then propose it — files touched, validation run, draft message — and commit on the user's yes for that change. Approval from an earlier turn does not carry forward.
- Pushing belongs to the user. Report what is committed and what is waiting; the remote moves when they say so.

Example:

```
feat(litellm): fall back from heavy to light while ixian is gaming

model-router answers 503 at once while console-mode holds Strata, so
heavy now falls back to heartbeat's Gemma instead of failing for the
whole gaming session. Named Qwen sizes keep no fallback: asking for a
size means that size, and a silent downgrade would hide the switch.
```

## Architecture

### Flake Structure
- `flake.nix` - Entry point defining all NixOS and Darwin configurations (`mkNixOSConfig` for servers, `mkNixOSDesktopConfig` for desktops, `mkDarwinConfig` for macOS)
- `machines/` - Per-machine configs (each has `default.nix`, `hardware-configuration.nix`, and — on every machine except `work-okta` and `nixiso` — `_config.nix`, `_networking.nix`, `_secrets.nix`, `secrets.sops.yaml`, `install.org`, and often a `disko/` directory)
- `modules/` - Reusable modules split by concern:
  - `modules/home-manager/` - User environment (programs as `_<name>.nix` files in `programs/`)
  - `modules/nixos/` - NixOS system config (boot, networking, users, impermanence, zfs)
  - `modules/macos/` - nix-darwin system config
  - `modules/shared/` - Cross-platform option schemas imported by both NixOS and Darwin (role, purpose, primaryUser, networking)
- `modules/services/` - 41 declarative service modules (each in its own directory)
- `lib/` - Shared helper libraries:
  - `persistence-helpers.nix` - Impermanence bind-mount guard (three-part condition: `impermanence && !isRootZFS && !zfsEnable`)
  - `systemd-helpers.nix` - Permission-fixing oneshot service generator (`mkPermissionService`)
  - `zfs-options.nix` - ZFS dataset option builder
  - `registry-helpers.nix` - Walks the allocation table into flat slot records (path, value, owner, note)
  - `registry-docs.nix` - Renders the allocation document and reports drift from the table
- `nix/pkgs/` - Custom package definitions (auto-discovered)
- `nix/overlays/` - Package overlays
- `nix/services/` - Custom NixOS service modules (nightscout, mailarchiver, matrix-authentication-service)
- `secrets/` - Shared sops-encrypted secrets
- `docs/` - Documentation:
  - `service-registry.org` - Generated **view** of the allocation table; the table itself is `modules/shared/registry.nix`
  - `architecture.org` - System architecture overview
  - `backup.org` - Backup strategy and procedures
  - `firmware.org` - Firmware update policy (fwupd is desktop-only) and the server procedure
  - `secrets-rotation.org` - Secrets rotation runbook
  - `inventory.org` - Packages, services, and fonts per machine
  - `desktop.org` - Desktop architecture (login, graphics, theming)
  - `zen.org` - Zen Browser configuration notes

### Custom Options Namespace

All configuration uses `homelab.*` options defined in the modules. The cross-platform identity schema lives in `modules/shared/options.nix`; platform-specific behavior lives in the NixOS and Darwin module trees.

```nix
homelab = {
  role = "server";  # or "desktop"
  purpose = "Main NAS";
  primaryUser = { userName = "masoodahmed"; userId = 1000; };
  networking = { hostName = "heartbeat"; domain = "mantannest.com"; };
  desktop = { enable = true; niri = { enable = true; }; shell = "none"; };
  stylix = { enable = true; wallpaper = ../../nix/wallpapers/cosy-retreat-sunset.png; };
  programs.emacs.enable = true;
  services.immich.enable = true;
};
```

### Theming (Stylix)
- Single source of truth at system level: `modules/nixos/_stylix.nix` (NixOS), `modules/macos/_stylix.nix` (Darwin)
- All settings (`homelab.stylix.*`) propagate to Home-Manager via Stylix's `autoImport` + `followSystem`
- HM-only target overrides (starship, waybar, zen-browser) are injected via `home-manager.sharedModules` in the system module
- Stylix is enabled by default on all machines; set `homelab.stylix.enable = false` only for an explicit opt-out
- **Server closure hygiene**: Servers disable GTK, Qt, KDE, GNOME, and `font-packages` Stylix targets (NixOS + HM), cursor theming, NixOS XDG sound/icon/mime assets, and HM `xdg.mime`. Without these gates the server closure pulls ~1 GB of Qt/GTK/Wayland/theme packages plus 247 MiB of fonts. The gates live in `_stylix.nix` (NixOS + HM targets, XDG) and `home.nix` (HM `xdg.mime`). Dropping `font-packages` is safe because the grub target bakes its `.pf2` at build time (350 KiB, no runtime refs) and the fontconfig target only writes font *names*
- Darwin Stylix does not support `stylix.cursor` (no cursor module in `darwinModules`)

### File Naming Convention
- `_` prefix for private/internal config files (e.g., `_config.nix`, `_networking.nix`)
- `default.nix` as main entry point for directories

### Code Style
- **Nested attribute sets**: Always use fully nested structure, never dot notation for attribute sets
  - Good: `services = { greetd = { enable = true; }; };`
  - Bad: `services.greetd = { enable = true; };`
  - This applies to all top-level options: `services`, `programs`, `security`, `environment`, etc.
  - It also applies to third-party settings DSLs and to paths with interpolated keys. Write `action = { close-window = {}; };` not `action.close-window = {};`, and `certs = { ${domain} = {...}; };` not `certs.${domain} = {...};`.
  - **Sole exemption**: disko disk layout (`modules/nixos/disko/`, `machines/*/disko/`) keeps `disk.root` / `zpool.rpool` to match upstream disko idiom. Everywhere else the rule holds with no exceptions.
- **Cross-platform HM modules**: If a shared Home Manager module writes to an option namespace provided only on one platform (or only on desktops), guard the `config` block with `lib.optionalAttrs (options.<path> ? <name>)`. Do **not** use `lib.mkIf` for this — `mkIf` still registers a conditional definition with the module system, which triggers "option does not exist" when the namespace is entirely absent. `optionalAttrs` evaluates at the Nix language level and returns `{}`, so no definition is registered at all. Do not try to make `imports` depend on `pkgs`/`config` to avoid missing-option errors; that causes module recursion. See `modules/home-manager/programs/zen/` for the canonical example.
- **Linux-only HM behavior**: Even when an option namespace exists on both platforms, gate writes that are only meaningful on Linux (e.g. `dconf`, `xdg.configFile."fontconfig/..."`, `bubblewrap` package, dbus-dependent activation) behind `lib.mkIf pkgs.stdenv.isLinux`. macOS uses Core Text / Keychain / `sandbox-exec` instead, so the same options either no-op silently or accumulate dead config in `~/.config/`.

### Persistence Model
- ZFS machines: ephemeral root via ZFS rollback to blank snapshot, persistent data in `/nix/persist`
- Non-ZFS machines (usul, caretaker, sonic): tmpfs root wiped on reboot, LUKS-encrypted ext4 at `/nix`, persistent data in `/nix/persist`
- Services that manage their own ZFS dataset bypass impermanence bind-mounts entirely
- The three-part guard in `lib/persistence-helpers.nix` handles all scenarios: `impermanence && !isRootZFS && !zfsEnable`
- Import the helper as: `persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};`

### Secrets Management
- sops-nix with age encryption
- Per-machine keys defined in `.sops.yaml`
- Shared secrets: `secrets/secrets.sops.yaml`
- Machine-specific: `machines/{name}/secrets.sops.yaml`
- Reference in config: `config.sops.secrets."path/to/secret".path`
- macOS key location: `~/.config/sops/age/keys.txt`

### NixOS Servers
- ZFS root filesystem with encryption (or LUKS+ext4 for non-ZFS machines)
- Impermanence: ephemeral root, persistent data in `/nix/persist`
- Immutable users (mutableUsers = false, passwords via sops)
- disko for declarative disk management

### Darwin / Homebrew Policy

Long-term direction on `work-okta` (the sole macOS machine) is to phase out Homebrew casks and `masApps` in favor of nixpkgs / Home Manager. Homebrew is a fallback for packages that don't yet build cleanly on Darwin via nixpkgs, not a permanent choice. On `work-okta` the corporate Artifactory proxy blocks all third-party taps, so shared taps/brews/casks are force-cleared in `machines/work-okta/_packages.nix`.

- For new Darwin packages, default to nixpkgs/HM. Only fall back to Homebrew when there's a concrete blocker.
- When falling back to a cask, leave a `TECH DEBT:` comment near the cask entry explaining what's blocking the nixpkgs route, and re-evaluate periodically.
- When a Darwin build breaks and the easy fix is "just use the cask," frame it as tech debt rather than the preferred solution.

### Known Technical Debt

- OpenCloud is pinned to 4.0.8. A tested 7.x upgrade crash-looped NATS/JetStream against the existing on-disk state; test migration on a non-production instance before changing the image.
- Collabora is pinned to 26.04.2.1.1 because the custom container entrypoint requires `/bin/bash`, which newer images removed. Replace the shell-dependent wrapper before upgrading.
- The Arr module carries temporary nixflix compatibility workarounds for Prowlarr host validation/readiness and Seerr Jellyfin URL configuration. Remove them when upstream nixflix supports the current APIs.
- nixflix notification provisioning can fail when Sonarr/Radarr/Lidarr reject an existing notification update with HTTP 400. Preserve the existing notification-reset workaround until the updater reports API response bodies and handles schema changes.
- Actual Budget, Immich, Karakeep, Lidarr, Open WebUI, Seerr, llama.cpp, SearXNG, and the MCP servers mcp-grafana, ha-mcp and mcp-searxng currently use packages from `nixpkgs-unstable` because the stable channel is behind or incompatible. Open WebUI is written against 0.13.x (stable has 0.12.5) and is nixpkgs' first non-free package in a service closure (builds via `allowUnfree`). Lidarr needs 3.1.6+ for nixflix's delay-profile API (stable has 3.1.0). mcp-grafana (the read-only Grafana MCP server on mentat, behind LiteLLM) needs 2.x for reading its token from a file and for the query guardrails (stable has 0.14.0). ha-mcp needs 9.x for its `/readonly` endpoint (stable has 7.x), and stable has no mcp-searxng. SearXNG scrapes engines that keep changing and blocking it, and stable's May 2026 snapshot met CAPTCHAs on its first searches. Re-test and remove each override when stable catches up.
- `work-okta` cannot use several third-party Homebrew taps because of corporate Artifactory restrictions. Treat those casks/brews as blocked fallbacks and periodically re-check nixpkgs/HM and Artifactory availability.
- Fingerprint login does not unlock GNOME Keyring; password login remains the workaround on affected desktops.
- Zen uses `MOZ_LEGACY_PROFILES=1` as an upstream profile-pinning workaround. Re-evaluate after upstream fixes the profile behavior.
- Custom packages with manually maintained versions, such as `cgm-remote-monitor`, need an explicit release-tracking decision before being considered fully automated.

Do not treat normal `flake.lock` pinning, cache-preserving input decisions, or deliberate vendor/non-free printer plugins as technical debt by themselves.

### Service Registry

`modules/shared/registry.nix` is the allocation table and the source of truth for UIDs,
GIDs, ports and public domain prefixes. It is exposed read-only as `homelab.registry`,
`homelab.registryProblems` reports collisions in it, and `docs/service-registry.org` is
its generated document — regenerate it with `just registry`, and `just test` fails
naming the disagreeing rows when the committed copy has drifted from the table. See
`AGENTS.md` (“The Allocation Table And Its Document”).

Before adding services, read the table for:
- Service user UIDs (start at 3000)
- Port allocations (avoid collisions)
- Group IDs (match UIDs)

### Adding a New Service
- Custom services (no upstream NixOS module) must set `isSystemUser = true` and `group` on their user definitions
- Services backed by upstream NixOS modules (e.g., immich, vaultwarden) do not need manual user config as the upstream module handles it
- Use `lib/persistence-helpers.nix` for impermanence bind-mounts
- Use `lib/systemd-helpers.nix` for permission-fixing oneshot services
- Use `lib/zfs-options.nix` for ZFS dataset options

## Research & Tool Routing

When the user describes a problem, pick the right tool yourself — they shouldn't have to name it. Rough routing for Nix work in this repo:

MCP servers come from LiteLLM's MCP gateway on mentat (`machines/mentat/_mcp.nix`), so in Claude Code their tools are named `mcp__plugin_claude-code-home-manager_litellm__<server>-<tool>`.

- **Option schema / type / default, and which version a channel carries now** → the `nixos-nix` tool (mcp-nixos): `action: "search"` with `type: "options"` or `"packages"`, `source` (`nixos`, `home-manager`, `darwin`, …) and `channel`. It queries search.nixos.org and the Home Manager and nix-darwin docs directly. For this flake's exact revisions, `nix eval` against the locked input stays authoritative.
- **Package version history / the nixpkgs commit that had a version** → `nixos-nix_versions`. It comes from NixHub, which lags: it can miss the newest versions a channel already has, so confirm a "latest" with `nixos-nix` search.
- **Fleet health, logs, metrics, alert state** → the `grafana-*` tools (read-only: Loki, Prometheus, alert rules, dashboards) instead of SSH. They don't wake ixian; SSH does.
- **Home Assistant states, history, logs, automation traces and config** → the `homeassistant-*` tools (read-only) instead of SSH and `podman exec` on heartbeat. Changing automations still goes through `automations.yaml` with a backup, as before; `homeassistant_admin` is not granted to Claude Code.
- **GitHub repos, issues, PRs and Actions runs** → the `github-*` tools (read-only, public repositories) or `gh`.
- **Web search and reading a page** → `searxng-searxng_web_search` and `searxng-web_url_read` (the home SearXNG on heartbeat). URL reading refuses internal addresses by design.
- **Idiomatic example, manual prose, third-party flake usage patterns** → the upstream repo or docs (context7 is not set up).
- **Anything in this repo** → local file inspection tools.
- **Fast-moving flake inputs** (niri, noctalia, llm-agents, zen-browser, betterfox) → fetch the upstream repo, since cached documentation may lag the flake input.

## Key Dependencies

- nixpkgs: `nixos-26.05`
- nixpkgs-unstable: `nixos-unstable` (followed by jovian, used to build ixian via `mkNixOSUnstableConfig`, and the source of the `actual-server`/`immich`/`karakeep`/`lidarr`/`open-webui`/`seerr`/`llama-cpp-vulkan`/`searxng`/`mcp-grafana`/`ha-mcp`/`mcp-searxng` packages that stable nixpkgs is behind on)
- home-manager: `release-26.05`
- nix-darwin: `nix-darwin-26.05`
- stylix: `release-26.05`
- niri: `epireyn/niri-flake` (fork of `sodiboo/niri-flake`; declarative Niri compositor config + Stylix integration. Included in `mkNixOSDesktopConfig`, not `mkNixOSConfig`, to avoid pulling niri into server closures. No nixpkgs `follows` — it must build against the fork's own nixpkgs to hit `niri-epireyn.cachix.org`, which covers 26.05)
- noctalia: `noctalia-dev/noctalia`, `cachix` branch (desktop shell, v5. HM module included in `mkNixOSDesktopConfig` via `home-manager.sharedModules`, not in shared `home.nix`, because the flake wrapper unconditionally pulls the shell package into every closure. No nixpkgs `follows` so builds resolve from `noctalia.cachix.org`; v4 lives on the `legacy-v4` branch)
- zen-browser: `0xc000022070/zen-browser-flake` (Zen Browser HM module; included in `desktopNixOSModules` via `home-manager.sharedModules` for NixOS desktops and in `mkDarwinConfig` for macOS, not in shared `home.nix`, because the flake wrapper unconditionally pulls heavyweight browser/Qt packages into every closure even when the program is never enabled)
- llm-agents (`numtide/llm-agents.nix`): the AI coding CLIs (`claude-code`, `codex`, `opencode`, `qwen-code`), updated daily and shipped with prebuilt packages in their own binary cache (`https://cache.numtide.com`). No nixpkgs `follows` — upstream only builds and tests against its own pinned `nixpkgs-unstable` and warns that following a stable branch **will** break eventually. Consumed via `inputs.llm-agents.packages.<system>.<name>` — **not** `overlays.shared-nixpkgs`, which builds against our nixpkgs and only hits their cache when our revision matches theirs. Enabled per tool through `homelab.programs.ai_tools` (usul only today)
- headplane: pinned to `v0.8.2`; nixos-26.05's native `services.headplane` module is `disabledModules`-ed in `flake.nix` so only the flake module declares the option
- mcp-nixos (`utensils/mcp-nixos`): the NixOS MCP server on mentat behind LiteLLM. Taken from upstream's flake (default branch, pinned only by `flake.lock`) because nixpkgs lags upstream; no binary cache, so it follows `nixpkgs-unstable`, which upstream builds against
- model-router (`masood09/model-router`): the OpenAI-compatible proxy that switches Strata sizes per request (`modules/services/model-router`). Follows nixpkgs (no binary cache); its NixOS module is in `sharedNixOSModules` and inert unless enabled. The package builds with Go 1.27 because the stable channel's default Go lacks a net/http fix
- LiteLLM (`modules/services/litellm`, on mentat): the upstream `ghcr.io/berriai/litellm-non_root` image under Podman, pinned by tag **and digest**, not the nixpkgs module, whose Prisma has no query engine wired (the DB features would download one at first start). Upstream cosign-signs every image and rotated the signing key on 2026-10-23 after the October GHCR supply-chain incident, so verify a new digest against the key from upstream commit `e82a3c6` before changing the pin (the command is in the `image` option's description). Track the LTS line (`v1.108.x` at the time of writing)
- authentik-nix: deliberately no nixpkgs `follows` (upstream doesn't support it; overriding causes a cache miss that OOMs the aarch64 SSO box)
- Other inputs: disko, impermanence, sops-nix, nix-homebrew, nix-minecraft, betterfox

**Binary-cache rule of thumb**: an input that publishes its own binary cache (cachix, `cache.numtide.com`, or any other) must *not* get `inputs.nixpkgs.follows`, and must be consumed via its own `packages` attr rather than an overlay. Substituters and public keys live in `modules/nixos/default.nix`.

## Machines

**NixOS servers**: accesscontrolsystem, commrelay, meshcontrol, watchfulsystem, caretaker, heartbeat, mentat
**NixOS desktops**: usul (primary laptop), sonic (laptop)
**macOS**: work-okta
**Other**: nixiso (minimal NixOS installer ISO)
