# AGENTS.md

This repository is a multi-machine Nix Flake for a homelab: NixOS servers, NixOS desktops, a NixOS HTPC, and one macOS machine, managed with `home-manager`, `nix-darwin`, `disko`, `sops-nix`, ZFS, and impermanence.

This is the single agent guide for `/home/masoodahmed/code/nix`. `CLAUDE.md` only points here; put new agent guidance in this file.

## Agent Skills

- **Issue tracker**: issues and specs live as GitHub issues in `masood09/nix`, operated with the `gh` CLI. See `docs/agents/issue-tracker.md`.
- **Triage labels**: one label per canonical role: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.
- **Domain docs**: single-context: `GLOSSARY.md` at the repo root plus `docs/adr/`. See `docs/agents/domain.md`.

## Scope And Layout

- Entry point: `flake.nix`. Builders: `mkNixOSConfig` (servers), `mkNixOSDesktopConfig` (desktops), `mkNixOSUnstableConfig` (ixian, on nixpkgs-unstable), `mkDarwinConfig` (macOS).
- Machine definitions: `machines/<name>/`. Each has `default.nix` and `hardware-configuration.nix`; every machine except `work-okta` and `nixiso` also has `_config.nix`, `_networking.nix`, `_secrets.nix`, `secrets.sops.yaml`, `install.org`, and often a `disko/` directory.
- Shared NixOS modules: `modules/nixos/` (boot, networking, users, impermanence, zfs)
- Shared Home Manager modules: `modules/home-manager/` (programs as `_<name>.nix` files in `programs/`)
- Shared Darwin modules: `modules/macos/`
- Cross-platform option schemas imported by both NixOS and Darwin: `modules/shared/` (role, purpose, primaryUser, networking)
- Service modules: `modules/services/<service>/`
- Custom NixOS service modules: `nix/services/` (nightscout, mailarchiver, matrix-authentication-service)
- Custom packages: `nix/pkgs/` (auto-discovered); overlays: `nix/overlays/`
- Shared helpers: `lib/`
  - `persistence-helpers.nix` — impermanence bind-mount guard
  - `systemd-helpers.nix` — permission-fixing oneshot generator (`mkPermissionService`)
  - `zfs-options.nix` — ZFS dataset option builder
- Secrets: `secrets/` (shared) and `machines/*/secrets.sops.yaml`
- Operational docs: `docs/`
  - `service-registry.org` — authoritative UIDs, GIDs, and port assignments
  - `architecture.org` — system architecture overview
  - `backup.org` — backup strategy and procedures
  - `firmware.org` — firmware update policy (fwupd is desktop-only) and the server procedure
  - `secrets-rotation.org` — secrets rotation runbook
  - `inventory.org` — packages, services, and fonts per machine
  - `desktop.org` — desktop architecture (login, graphics, theming)
  - `zen.org` — Zen Browser configuration notes

## Agent Priorities

- Prefer minimal, local changes that match existing patterns.
- Do not invent a new module structure if an adjacent module already shows the right pattern.
- Preserve cross-platform behavior: NixOS and Darwin share some option schemas but not all implementations.
- Never hardcode secrets; use `sops-nix` secret paths.
- Before adding a new service, check `docs/service-registry.org` for UID/GID and port allocations.

## Build, Lint, And Validation Commands

Primary commands live in `justfile`.

- List available tasks: `just`
- Format repo: `just fmt` (alejandra)
- Check formatting only: `nix fmt -- --check .`
- Lint repo: `just lint`; direct: `statix check .`
- Standard local validation (format check + lint, no auto-fix): `just preflight`
- Full validation (every NixOS host evaluated to its toplevel so assertions run, sops, lock drift): `just test`, a few minutes. Darwin hosts are not covered.
- Diff one NixOS host's ports, uids and gids against `main` or another revision: `just eval-diff <host> [rev]`. Exits 1 on any difference; `lib/eval-values.nix` says what it does not see.
- Update flake inputs: `just up`
- Build installer ISO: `just build-iso`
- Garbage collect: `just gc` (default 7d retention) or `just gc age=30d`. Automatic GC also runs Sun 06:00 with 14d retention (`modules/nixos/_gc.nix`).
- Verify/repair the nix store: `just repair`
- Rotate sops keys: `just sops-rotate` (requires a clean git tree); update key files: `just sops-update` (interactive)

### Deployment Is Not An Agent Action

`just deploy`, `just machine=<name> deploy`, `darwin-rebuild switch`, and `nixos-rebuild switch` are **user-run commands**. Stop at `just preflight` and hand back. The user runs activation themselves so they can watch the output and choose when to apply. Only run a deploy command if the user explicitly asks for it in that turn.

## Commit Messages

Use Conventional Commits: `<type>(<scope>): <summary>`, a blank line, then a detailed body.

```
feat(litellm): fall back from heavy to light while ixian is gaming

model-router answers 503 at once while console-mode holds Strata, so
heavy now falls back to heartbeat's Gemma instead of failing for the
whole gaming session. Named Qwen sizes keep no fallback: asking for a
size means that size, and a silent downgrade would hide the switch.
```

- Types: `feat`, `fix`, `refactor`, `chore`, `docs`, `perf`, `test`. Use `fix` when the change corrects behavior, `feat` when it adds capability.
- Scope is the product feature the change belongs to: the service (`litellm`, `headscale`, `authentik`), the shared module or helper (`disko`, `stylix`, `persistence-helpers`), or the machine (`heartbeat`, `work-okta`) when the change is host-local.
- Summary is imperative mood, lowercase after the type prefix, no trailing period, 72 characters or fewer.
- The body explains why the change was made and the operational constraint behind it — what breaks if it is reverted — not a narration of the diff. Every commit carries a detailed body.
- One commit per logical change. Keep unrelated changes separate: service wiring, secrets, DNS records, and docs-only policy changes each get their own commit.

### Committing Is Not An Agent Action

Committing and pushing are **user-run actions**. Make the change, validate it, and hand the working tree back: do not `git add`, `git commit`, or `git push` unless the user asks for it in that turn. A request to change configuration is not a request to commit it, and an instruction from an earlier turn does not carry forward.

## Test Strategy

There is no conventional unit-test suite in this repo. Validation is mostly Nix evaluation, targeted builds, and deployment-safe checks.

- Full validation without building: `just test` (wraps `./test-flake.sh`)
- Flake metadata: `nix flake metadata`
- Show flake outputs: `nix flake show`
- Parse one file for syntax: `nix-instantiate --parse path/to/file.nix`

## Running A Single Test

Because this repo is configuration-heavy, a “single test” usually means evaluating or building one host, one output, or one file.

- Evaluate one NixOS host: `nix eval .#nixosConfigurations.heartbeat.config.system.name`
- Build one NixOS host: `nix build .#nixosConfigurations.heartbeat.config.system.build.toplevel`
- Evaluate one Darwin host: `nix eval .#darwinConfigurations.work-okta.system.primaryUser`
- Build one Darwin host: `nix build .#darwinConfigurations.work-okta.system`
- Build one custom package: `nix build .#mailarchiver`
- Check one Nix expression parses: `nix-instantiate --parse modules/services/mailarchiver/default.nix`

When changing only one machine or service, prefer the narrowest command that exercises that change first.

## Recommended Validation By Change Type

- Nix formatting/style only: `nix fmt -- --check . && statix check .`
- Shared module change: `just preflight` plus at least one affected host eval/build (and ixian when the module must also work on unstable)
- Machine-only change: evaluate or build only that machine
- Service module change: evaluate/build a machine that enables that service
- Moving or changing a port, UID or GID: `just eval-diff <host>` for each host that enables the service
- Flake wiring change: run `just test`
- Installer change: `just build-iso`

## Machines

NixOS servers (built with `mkNixOSConfig`):

- `accesscontrolsystem` — Authentik SSO
- `caretaker` — DNS, Tailscale (non-ZFS: LUKS + ext4)
- `commrelay` — Matrix, monitoring
- `guild` — CI/CD and binary cache
- `heartbeat` — NAS, primary services
- `meshcontrol` — Headscale VPN control
- `mentat` — secondary DNS, LiteLLM gateway
- `watchfulsystem` — monitoring, uptime

NixOS desktops (built with `mkNixOSDesktopConfig`, which adds niri/noctalia/zen-browser):

- `usul` — primary laptop (non-ZFS)
- `sonic` — family laptop, dual-user (non-ZFS)

NixOS HTPC (built with `mkNixOSUnstableConfig`, the only host on nixpkgs-unstable because Jovian requires it):

- `ixian` — `role = "htpc"`: Gamescope/Steam console and AI inference (non-ZFS root). Shared modules must evaluate on both stable and unstable.

Darwin hosts (`mkDarwinConfig`):

- `work-okta` — the sole macOS machine; has no `_config.nix` (options live in `default.nix`)

Other:

- `nixiso` — minimal installer ISO, built directly by `nixpkgs.lib.nixosSystem` in `flake.nix`

## Formatting Rules

- Formatting is handled by `alejandra` via `nix fmt`.
- Linting is handled by `statix`.
- Do not hand-format in a way that fights the formatter.
- Keep files ASCII unless the file already uses Unicode and there is a good reason.

## Nix Style Guidelines

- Use fully nested attribute sets, not dotted attribute assignment for nested config.
- Preferred:

```nix
services = {
  greetd = {
    enable = true;
  };
};
```

- Avoid:

```nix
services.greetd = {
  enable = true;
};
```

- Keep attribute trees visually shallow and grouped by subsystem.
- The rule is absolute outside `disko/`. It applies to all top-level option trees (`services`, `programs`, `security`, `environment`, …), to third-party settings DSLs (write `action = { close-window = {}; };`, not `action.close-window = {};`), and to paths with interpolated keys (`certs = { ${domain} = {...}; };`, not `certs.${domain} = {...};`).
- The only exemption is disko disk layout (`modules/nixos/disko/`, `machines/*/disko/`), where `disk.root` / `zpool.rpool` match upstream disko idiom.
- Use one attribute per line for lists unless the list is tiny and already formatted that way.
- Favor `inherit (...) foo bar;` when it reduces repetition and keeps ownership clear.

## Imports And File Organization

- Use `default.nix` as the entry point for directories.
- Files prefixed with `_` are private/internal helpers, such as `_config.nix` or `_networking.nix`.
- In machine `default.nix` files, keep local machine imports together, then shared module directories.
- In module directories, import submodules unconditionally and gate behavior inside each module.
- Do not make `imports` depend on `config` or `pkgs`; that can trigger module recursion.

## Module Patterns

- Typical argument set order is `{ config, lib, pkgs, ... }:` or a small variant.
- Use `let` bindings for `cfg = ...`, `homelabCfg = config.homelab`, and other repeated expressions.
- Define options with `lib.mkOption` and `lib.mkEnableOption`.
- Use explicit Nix types: `lib.types.str`, `lib.types.int`, `lib.types.port`, `lib.types.enum`, `lib.types.nullOr`, `lib.types.listOf`, `lib.types.attrsOf`.
- Use `lib.mkIf` to gate optional config whose options always exist.
- Use `lib.mkMerge`, `lib.optionalAttrs`, and `lib.optionals` to compose conditional pieces.

### Cross-Platform Home Manager Modules

- When a shared HM module writes to an option namespace that exists only on one platform (or only on desktops), guard the `config` block with `lib.optionalAttrs (options.<path> ? <name>)`. `optionalAttrs` evaluates at the Nix language level and returns `{}`, so no definition is registered. `lib.mkIf` is the wrong tool here: it still registers a conditional definition, which fails with "option does not exist" when the namespace is absent. Canonical example: `modules/home-manager/programs/zen/`.
- Even when a namespace exists on both platforms, gate Linux-only writes (`dconf`, `xdg.configFile."fontconfig/..."`, the `bubblewrap` package, dbus-dependent activation) behind `lib.mkIf pkgs.stdenv.isLinux`. macOS uses Core Text / Keychain / `sandbox-exec`, so these either no-op or leave dead config in `~/.config/`.

## Naming Conventions

- Repository option namespace: `homelab.*`
- Shared machine identity lives under `homelab.role` (`server`, `desktop`, or `htpc`), `homelab.purpose`, `homelab.primaryUser`, and `homelab.networking`, defined in `modules/shared/options.nix`.
- Local module variables usually use `cfg` for the module config and `homelabCfg` for top-level repo config.
- Service modules typically live in `modules/services/<service>/` with `default.nix` plus `options.nix` and supporting files.
- Custom packages live in `nix/pkgs/<name>/default.nix` and are auto-discovered.

```nix
homelab = {
  role = "server";
  purpose = "Main NAS";
  primaryUser = { userName = "masoodahmed"; userId = 1000; };
  networking = { hostName = "heartbeat"; domain = "mantannest.com"; };
  desktop = { enable = true; niri = { enable = true; }; shell = "none"; };
  stylix = { enable = true; wallpaper = ../../nix/wallpapers/cosy-retreat-sunset.png; };
  programs.emacs.enable = true;
  services.immich.enable = true;
};
```

## Types, Defaults, And Option Design

- Prefer declarative options over ad hoc literals in machine configs.
- Add sane defaults where they are truly global; otherwise require explicit values.
- Use enums instead of free-form strings when the valid values are known.
- Keep shared schema in `modules/shared/options.nix`; keep platform-specific implementation in `modules/nixos/` or `modules/macos/`.

## Error Handling And Safety

- Prefer `assertions` with clear messages for invalid configuration combinations.
- Gate dependent services explicitly, for example requiring PostgreSQL or MongoDB when needed.
- Use `lib.mkIf` rather than partial config that silently misconfigures a service.

## Adding A New Service

- Allocate UIDs (service users start at 3000), GIDs (match the UID), and ports from `docs/service-registry.org` instead of inventing values.
- Custom services (no upstream NixOS module) must set `isSystemUser = true;` and `group = "<name>";` on their user definitions. Services backed by upstream NixOS modules (immich, vaultwarden, …) leave user config to the upstream module.
- Use `lib/persistence-helpers.nix` for impermanence bind-mounts, `lib/systemd-helpers.nix` for permission-fixing oneshot services, and `lib/zfs-options.nix` plus existing ZFS dataset patterns for persisted service data.

## Persistence Model

- ZFS machines: ephemeral root via ZFS rollback to a blank snapshot; persistent data in `/nix/persist`.
- Non-ZFS machines (usul, sonic, caretaker, ixian): tmpfs root wiped on reboot, LUKS-encrypted ext4 at `/nix`, persistent data in `/nix/persist`.
- Services that manage their own ZFS dataset bypass impermanence bind-mounts entirely.
- The guard in `lib/persistence-helpers.nix` handles every case with one condition: `impermanence && !isRootZFS && !zfsEnable`.
- Import it as `persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};`.

## Secrets

- sops-nix with age encryption; per-machine keys in `.sops.yaml`.
- Shared secrets: `secrets/secrets.sops.yaml`; machine-specific: `machines/<name>/secrets.sops.yaml`.
- Reference secrets through `config.sops.secrets."path/to/secret".path`.
- macOS key location: `~/.config/sops/age/keys.txt`.
- Do not commit plaintext credentials, tokens, or generated secret material.

## NixOS Servers

- ZFS root with encryption, or LUKS + ext4 on non-ZFS machines.
- Impermanence: ephemeral root, persistent data in `/nix/persist`.
- Immutable users (`mutableUsers = false`, passwords via sops).
- disko for declarative disk management.

## Theming (Stylix)

- Single source of truth at system level: `modules/nixos/_stylix.nix` (NixOS), `modules/macos/_stylix.nix` (Darwin). All `homelab.stylix.*` settings propagate to Home Manager via Stylix's `autoImport` + `followSystem`.
- HM-only target overrides (starship, waybar, zen-browser) are injected via `home-manager.sharedModules` in the system module.
- Stylix is enabled by default on all machines; set `homelab.stylix.enable = false` only for an explicit opt-out.
- **Server closure hygiene**: servers disable the GTK, Qt, KDE, GNOME, and `font-packages` Stylix targets (NixOS + HM), cursor theming, NixOS XDG sound/icon/mime assets, and HM `xdg.mime`. Without these gates every server closure pulls ~1 GB of Qt/GTK/Wayland/theme packages plus 247 MiB of fonts. The gates live in `_stylix.nix` (NixOS + HM targets, XDG) and `home.nix` (HM `xdg.mime`). Dropping `font-packages` is safe because the grub target bakes its `.pf2` at build time (350 KiB, no runtime refs) and the fontconfig target only writes font *names*.
- Darwin Stylix does not support `stylix.cursor` (no cursor module in `darwinModules`).

## Darwin / Homebrew Policy

The long-term direction on `work-okta` is to phase out Homebrew casks and `masApps` in favor of nixpkgs / Home Manager. Homebrew is a fallback for packages that don't yet build cleanly on Darwin via nixpkgs. The corporate Artifactory proxy blocks all third-party taps, so shared taps/brews/casks are force-cleared in `machines/work-okta/_packages.nix`.

- New Darwin packages default to nixpkgs/HM; fall back to Homebrew only for a concrete blocker.
- A fallback cask carries a `TECH DEBT:` comment next to it naming the blocker, and is re-evaluated periodically.
- When a Darwin build breaks and the easy fix is "just use the cask," frame it as tech debt, not the preferred solution.

## Key Dependencies

- nixpkgs: `nixos-26.05`
- nixpkgs-unstable: `nixos-unstable` (followed by jovian, used to build ixian via `mkNixOSUnstableConfig`, and the source of the `actual-server`/`immich`/`karakeep`/`lidarr`/`open-webui`/`seerr`/`llama-cpp-vulkan`/`searxng`/`mcp-grafana`/`ha-mcp`/`mcp-searxng` packages stable is behind on)
- home-manager: `release-26.05`; nix-darwin: `nix-darwin-26.05`; stylix: `release-26.05`
- niri: `epireyn/niri-flake` (fork of `sodiboo/niri-flake`; declarative Niri config + Stylix integration). Included in `mkNixOSDesktopConfig`, not `mkNixOSConfig`, to keep niri out of server closures. No nixpkgs `follows`: it must build against the fork's own nixpkgs to hit `niri-epireyn.cachix.org`, which covers 26.05.
- noctalia: `noctalia-dev/noctalia`, `cachix` branch (desktop shell, v5; v4 lives on `legacy-v4`). HM module included in `mkNixOSDesktopConfig` via `home-manager.sharedModules`, not in shared `home.nix`, because the flake wrapper unconditionally pulls the shell package into every closure. No nixpkgs `follows`, so builds resolve from `noctalia.cachix.org`.
- zen-browser: `0xc000022070/zen-browser-flake`. HM module included in `desktopNixOSModules` (NixOS desktops) and `mkDarwinConfig` (macOS), not in shared `home.nix`, because the wrapper unconditionally pulls heavyweight browser/Qt packages into every closure.
- llm-agents (`numtide/llm-agents.nix`): AI coding CLIs (`claude-code`, `codex`, `opencode`, `qwen-code`), updated daily with prebuilt packages in `https://cache.numtide.com`. No nixpkgs `follows`: upstream only builds against its own pinned `nixpkgs-unstable` and warns that following stable **will** break. Consume via `inputs.llm-agents.packages.<system>.<name>`, not `overlays.shared-nixpkgs` (which builds against our nixpkgs and only hits their cache when revisions match). Enabled per tool through `homelab.programs.ai_tools` (usul only today).
- headplane: pinned to `v0.8.2`; nixos-26.05's native `services.headplane` module is `disabledModules`-ed in `flake.nix` so only the flake module declares the option.
- mcp-nixos (`utensils/mcp-nixos`): the NixOS MCP server on mentat behind LiteLLM. Taken from upstream's flake (default branch, pinned only by `flake.lock`) because nixpkgs lags; no binary cache, so it follows `nixpkgs-unstable`, which upstream builds against.
- model-router (`masood09/model-router`): the OpenAI-compatible proxy that switches Strata sizes per request (`modules/services/model-router`). Follows nixpkgs (no binary cache); its NixOS module is in `sharedNixOSModules` and inert unless enabled. Builds with Go 1.27 because stable's default Go lacks a net/http fix.
- LiteLLM (`modules/services/litellm`, on mentat): the upstream `ghcr.io/berriai/litellm-non_root` image under Podman, pinned by tag **and digest**, not the nixpkgs module (whose Prisma has no query engine wired; the DB features would download one at first start). Upstream cosign-signs every image and rotated the signing key on 2026-10-23 after the October GHCR supply-chain incident, so verify a new digest against the key from upstream commit `e82a3c6` before changing the pin (the command is in the `image` option's description). Track the LTS line (`v1.108.x` at the time of writing).
- authentik-nix: deliberately no nixpkgs `follows` (upstream doesn't support it; overriding causes a cache miss that OOMs the aarch64 SSO box).
- Other inputs: disko, impermanence, sops-nix, nix-homebrew, nix-minecraft, betterfox.

**Binary-cache rule**: an input that publishes its own binary cache (cachix, `cache.numtide.com`, or any other) must *not* get `inputs.nixpkgs.follows`, and is consumed via its own `packages` attr rather than an overlay. Substituters and public keys live in `modules/nixos/default.nix`.

## Research And Tool Routing

Pick the right tool for the problem yourself; the user shouldn't have to name it. MCP servers come from LiteLLM's MCP gateway on mentat (`machines/mentat/_mcp.nix`); in Claude Code their tools are named `mcp__plugin_claude-code-home-manager_litellm__<server>-<tool>`.

- **Option schema / type / default, and which version a channel carries now** → `nixos-nix` (mcp-nixos): `action: "search"` with `type: "options"` or `"packages"`, `source` (`nixos`, `home-manager`, `darwin`, …) and `channel`. For this flake's exact revisions, `nix eval` against the locked input stays authoritative.
- **Package version history / the nixpkgs commit that had a version** → `nixos-nix_versions` (NixHub, which lags; confirm a "latest" with `nixos-nix` search).
- **Fleet health, logs, metrics, alert state** → the `grafana-*` tools (read-only: Loki, Prometheus, alert rules, dashboards) instead of SSH. They don't wake ixian; SSH does.
- **Home Assistant states, history, logs, automation traces and config** → the `homeassistant-*` tools (read-only) instead of SSH and `podman exec` on heartbeat. Changing automations still goes through `automations.yaml` with a backup; `homeassistant_admin` is not granted to agents.
- **GitHub repos, issues, PRs and Actions runs** → the `github-*` tools (read-only, public repositories) or `gh`.
- **Web search and reading a page** → `searxng-searxng_web_search` and `searxng-web_url_read` (home SearXNG on heartbeat). URL reading refuses internal addresses by design.
- **Idiomatic examples, manual prose, third-party flake usage patterns** → the upstream repo or docs (context7 is not set up).
- **Fast-moving flake inputs** (niri, noctalia, llm-agents, zen-browser, betterfox) → fetch the upstream repo, since cached documentation may lag the flake input.
- **Anything in this repo** → local file inspection tools.

## Known Technical Debt

- OpenCloud is pinned to 4.0.8. A tested 7.x upgrade crash-looped NATS/JetStream against the existing on-disk state; test migration on a non-production instance before changing the image.
- Collabora is pinned to 26.04.2.1.1 because the custom container entrypoint requires `/bin/bash`, which newer images removed. Replace the shell-dependent wrapper before upgrading.
- The Arr module carries temporary nixflix compatibility workarounds for Prowlarr host validation/readiness and Seerr Jellyfin URL configuration. Remove them when upstream nixflix supports the current APIs.
- nixflix notification provisioning can fail when Sonarr/Radarr/Lidarr reject an existing notification update with HTTP 400. Preserve the existing notification-reset workaround until the updater reports API response bodies and handles schema changes.
- Actual Budget, Immich, Karakeep, Lidarr, Open WebUI, Seerr, llama.cpp, SearXNG, and the MCP servers mcp-grafana, ha-mcp and mcp-searxng use packages from `nixpkgs-unstable` because stable is behind or incompatible. Open WebUI is written against 0.13.x (stable has 0.12.5) and is nixpkgs' first non-free package in a service closure (builds via `allowUnfree`). Lidarr needs 3.1.6+ for nixflix's delay-profile API (stable has 3.1.0). mcp-grafana (the read-only Grafana MCP server on mentat, behind LiteLLM) needs 2.x for reading its token from a file and for the query guardrails (stable has 0.14.0). ha-mcp needs 9.x for its `/readonly` endpoint (stable has 7.x), and stable has no mcp-searxng. SearXNG scrapes engines that keep changing and blocking it, and stable's May 2026 snapshot met CAPTCHAs on its first searches. Re-test and remove each override when stable catches up.
- `work-okta` cannot use several third-party Homebrew taps because of corporate Artifactory restrictions. Treat those casks/brews as blocked fallbacks and periodically re-check nixpkgs/HM and Artifactory availability.
- Fingerprint login does not unlock GNOME Keyring; password login remains the workaround on affected desktops.
- Zen uses `MOZ_LEGACY_PROFILES=1` as an upstream profile-pinning workaround. Re-evaluate after upstream fixes the profile behavior.
- Custom packages with manually maintained versions, such as `cgm-remote-monitor`, need an explicit release-tracking decision before being considered fully automated.

Do not treat normal `flake.lock` pinning, cache-preserving input decisions, or deliberate vendor/non-free printer plugins as technical debt by themselves.

## Comments And Documentation

- Keep the existing style of concise, high-signal comments.
- Add comments when the constraint is non-obvious, cross-platform, or operationally important.
- Prefer explaining why a rule exists, not narrating obvious syntax.

## Practical Workflow For Agents

- Read the nearest similar file before editing.
- Make the smallest change that preserves current architecture.
- Run narrow validation first, then broader validation if the change touches shared code.
- If you add or modify a service, verify registry assignments and dependency assertions.
- If you touch shared module plumbing, validate at least one Linux host and one Darwin host when relevant.
