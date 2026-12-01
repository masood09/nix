# AGENTS.md

This repository is a multi-machine Nix Flake for a homelab: NixOS servers, NixOS desktops, a NixOS HTPC, and one macOS machine, managed with `home-manager`, `nix-darwin`, `disko`, `sops-nix`, ZFS, and impermanence.

This is the single agent guide for `/home/masoodahmed/code/nix`. `CLAUDE.md` only points here; put new agent guidance in this file, or in a `docs/` file that it points to when only some tasks need it.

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
  - `eval-values.nix` — the ports and ids `just eval-diff` compares
  - `registry.nix` — the Registry: every port, UID and GID the NixOS hosts claim; also the flake output `lib.registry`
  - `registry-option.nix` — declares a read-only option whose number the Registry decides, and writes the description that marks an option as Registry-backed
  - `registry-check.nix` — the Registry table check (collisions, Blocks, entry shape), run by `just preflight` and asserted on every NixOS host
  - `registry-coverage.nix` — checks that the table holds every port a host opens and every UID and GID it pins; asserted on every NixOS host (`registry-facts.nix` reads the host) and run over the fleet by `registry-fleet-check.nix`
  - `registry-option-check.nix` — checks every Registry-backed option on a host is read-only, declares no default, carries the helper's description unchanged, and holds a number that identity holds; run over the fleet by `registry-fleet-check.nix`, and deliberately not asserted per host
  - `registry-option-facts.nix` — one host's Registry-backed options, as the option check reads them
  - `registry-listing.nix` — renders `docs/service-registry.org` from the table; fixture tests for all three in `lib/tests/`
  - `persistence-helpers.nix` — impermanence bind-mount guard
  - `systemd-helpers.nix` — permission-fixing oneshot generator (`mkPermissionService`)
  - `zfs-options.nix` — ZFS dataset option builder
- Secrets: `secrets/` (shared) and `machines/*/secrets.sops.yaml`
- Operational docs: `docs/`
  - `service-registry.org` — generated listing of the Registry (ports, UIDs, GIDs, next free per Block); do not edit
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
- UID/GID and port allocations are declared in the Registry (`lib/registry.nix`): add or change one there and run `just registry`. `docs/service-registry.org` is its generated, read-only view.

## Build, Lint, And Validation Commands

Primary commands live in `justfile`.

- List available tasks: `just`
- Format repo: `just fmt` (alejandra)
- Check formatting only: `nix fmt -- --check .`
- Lint repo: `just lint`; direct: `statix check .`
- Standard local validation (format check, lint, Registry tests, table check and stale-listing check, no auto-fix): `just preflight`
- Regenerate `docs/service-registry.org` after changing `lib/registry.nix`: `just registry`
- Full validation (every NixOS host evaluated to its toplevel so assertions run, Registry coverage and the Registry option check across the fleet, sops, lock drift): `just test`, a few minutes. Darwin hosts are not covered.
- Diff one NixOS host's ports, uids and gids against `main` or another revision: `just eval-diff <host> [rev]`. Exits 1 on a difference and 2 if it cannot compare. "No difference" covers only what it collects: when a change touches something `lib/eval-values.nix` lists as not collected, check that separately.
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

### Committing Needs User Approval

Committing is the **agent's responsibility**, done **only with the user's approval**. After making and validating a change, say what you propose to commit (the split and each summary line) and ask. Once approved, stage and commit it yourself. Approval covers the changes it was asked about: a request to change configuration is not approval to commit it, and later changes need their own approval. Pushing needs approval too, and approval to commit does not include it.

## Test Strategy

The only unit tests are the Registry's fixture tests (`lib/tests/`, `lib.runTests`), run by `just preflight` as the `registry-table` flake check, which also checks the real table and that the listing is current. Otherwise validation is mostly Nix evaluation, targeted builds, and deployment-safe checks.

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
- Shared machine identity lives under `homelab.role` (`server`, `desktop`, or `htpc`), `homelab.purpose`, `homelab.primaryUser`, and `homelab.networking`, defined in `modules/shared/options.nix`. The exception is `homelab.primaryUser.userId`, which is NixOS-only (`modules/nixos/default.nix`).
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

- Declare every port, UID and GID in the Registry (`lib/registry.nix`) under the service's identity (its `homelab.services.<name>` name, else the upstream name), then run `just registry` and commit the regenerated `docs/service-registry.org` with it. Never edit the listing. `just preflight` fails on a collision, an `assigned` number outside its Block, or a stale listing.
- A module takes its numbers from the table. Declare each of its own port, UID and GID options with `(forIdentity "<identity>").option` from `lib/registry-option.nix`, and set it under `config` from that identity's `entry` (a group ID from its `gid`, which fails rather than guess where a service shares another identity's group), outside the enable gate and not as a `default`. Set an upstream option, such as `services.grafana.settings.server.http_port`, from the table at normal priority, and pass a number no option exposes from the table into the service's config. `modules/services/actual/options.nix` is the pattern. A host cannot override such an option; one that needs a different number is a new identity. A module not yet moved onto the table must state the same numbers as its entry.
- Every NixOS host asserts coverage: a firewall, OCI or VPN-namespace port it opens, or a UID or GID it pins, that no entry holds fails the build. `just test` judges the whole fleet at once (alone: `nix eval --raw .#checks.x86_64-linux.registry.drvPath`). Coverage also reads nixflix's numbers, and nothing else: a number that shows up in none of these goes unseen, such as a loopback listener set only in a service's settings, so passing it does not show that a number is registered.
- The option check is judged over the fleet by `just test`, not asserted on a host: it guards how modules are written, which the host's own assertions do not need to repeat. Unlike coverage it judges the option, so a number another identity holds is a fault even though the table has it. A host that needs a different number is a new identity.
- Choosing a number: prefer the upstream number (origin `upstream`) when it is free. Otherwise take the Block's next free number (origin `assigned`), shown under each Block in the listing. Service users take their UID from the service Block, and the GID matches it.
- Removing a service: keep its numbers that lie in a Block, with a note starting `Retired:`. IDs are never reused across the fleet, and a deleted entry would be offered again as next free while files or backups may still carry it.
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

Read `docs/agents/dependencies.md` before adding, bumping or re-pointing a flake input (including `follows` and binary caches), choosing where a package comes from, changing where a flake input's module is imported or disabled, or changing the LiteLLM image pin.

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

A workaround for an upstream bug, lag or restriction that has a condition for removing it gets an entry in `docs/agents/tech-debt.md` naming that condition, added in the same change as the workaround and deleted with it. Normal `flake.lock` pinning, cache-preserving input decisions, and deliberate vendor/non-free printer plugins are not technical debt by themselves.

Read that file before updating a flake input, or changing a pinned image or package version, a package taken from `nixpkgs-unstable`, a Homebrew cask or tap, or a compatibility workaround.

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
