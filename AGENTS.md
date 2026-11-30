# AGENTS.md

This repository is a multi-machine Nix Flake for a homelab: NixOS servers, NixOS desktops, and macOS machines managed with `home-manager`, `nix-darwin`, `disko`, `sops-nix`, ZFS, and impermanence.

Use this file as the fast-start guide for coding agents working in `/home/masoodahmed/code/nix`.

## Scope And Layout

- Entry point: `flake.nix`
- Machine definitions: `machines/<name>/`
- Shared NixOS modules: `modules/nixos/`
- Shared Home Manager modules: `modules/home-manager/`
- Shared Darwin modules: `modules/macos/`
- Service modules: `modules/services/`
- Custom NixOS service modules: `nix/services/`
- Custom packages: `nix/pkgs/`
- Shared helpers: `lib/`
- Operational docs: `docs/`
- Allocation table: `modules/shared/registry.nix`, and its generated document `docs/service-registry.org`
- Secrets: `secrets/` and `machines/*/*.sops.yaml`

## Agent Priorities

- Prefer minimal, local changes that match existing patterns.
- Do not invent a new module structure if an adjacent module already shows the right pattern.
- Preserve cross-platform behavior: NixOS and Darwin share some option schemas but not all implementations.
- Never hardcode secrets; use `sops-nix` secret paths.
- Before adding a new service, take UID/GID and port allocations from the allocation table
  in `modules/shared/registry.nix`, not from `docs/service-registry.org`, which is that
  table's generated document (see “The Allocation Table And Its Document”).

## Build, Lint, And Validation Commands

Primary commands live in `justfile`.

- List available tasks: `just`
- Format repo: `just fmt`
- Check formatting only: `nix fmt -- --check .`
- Lint repo: `just lint`
- Direct linter invocation: `statix check .`
- Run standard local validation: `just preflight`
- Run full validation (all hosts): `just test`
- Regenerate `docs/service-registry.org` from the allocation table: `just registry`
- Update flake inputs: `just up`
- Build installer ISO: `just build-iso`
- Garbage collect: `just gc` (or `just gc age=30d`)
- Verify/repair the nix store: `just repair`
- Rotate sops keys: `just sops-rotate` (requires a clean git tree); update key files: `just sops-update`

### Deployment Is Not An Agent Action

`just deploy`, `just machine=<name> deploy`, `darwin-rebuild switch`, and `nixos-rebuild switch` are **user-run commands**. Stop at `just preflight` and hand back. The user runs activation themselves so they can watch the output and choose when to apply. Only run a deploy command if the user explicitly asks for it in that turn.

## Commit Messages

Use Conventional Commits: `<type>(<scope>): <summary>`, a blank line, then a detailed body.

```
feat(litellm): fall back from heavy to light while ixian is gaming

<why the change exists, the constraint that drove it, and what breaks if it
is reverted — not a narration of the diff>
```

- Types: `feat`, `fix`, `refactor`, `chore`, `docs`, `perf`, `test`. Use `fix` when the change corrects behavior, `feat` when it adds capability.
- Scope is the product feature the change belongs to: the service (`litellm`, `headscale`, `authentik`), the shared module or helper (`disko`, `stylix`, `persistence-helpers`), or the machine (`heartbeat`, `work-okta`) when the change is host-local.
- Summary is imperative mood, lowercase after the type prefix, no trailing period, 72 characters or fewer.
- The body explains why the change was made and the operational constraint behind it. Single-line commits are acceptable only for trivial edits such as version bumps.
- One commit per logical change. Keep unrelated changes separate: service wiring, secrets, DNS records, and docs-only policy changes each get their own commit.

### Committing Is An Agent Action, With Permission

Make the change, validate it, then propose the commit: the files it touches, the validation that ran, and the message you intend. Commit after the user says yes to that change in that turn. A request to change configuration is not permission to commit it, and permission from an earlier turn does not carry forward.

Pushing is the user's alone. Report what is committed and which commits are waiting, and leave the remote untouched unless the user asks for it in that turn.

## Test Strategy

There is no conventional unit-test suite in this repo. Validation is mostly Nix evaluation, targeted builds, and deployment-safe checks.

- Full fast validation: `just test` (wraps `./test-flake.sh`)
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
- Allocation table change: `just registry`, then `just test` (its step 6 fails if the
  generated document was left stale)
- Shared module change: `just preflight` plus at least one affected host eval/build
- Machine-only change: evaluate or build only that machine
- Service module change: evaluate/build a machine that enables that service
- Flake wiring change: run `just test`
- Installer change: `just build-iso`

## Important Machines

NixOS servers (built with `mkNixOSConfig`):

- `accesscontrolsystem` — Authentik SSO
- `caretaker` — DNS, Tailscale (non-ZFS: LUKS + ext4)
- `commrelay` — Matrix, monitoring
- `heartbeat` — NAS, primary services
- `meshcontrol` — Headscale VPN control
- `mentat` — secondary DNS, LiteLLM gateway
- `watchfulsystem` — monitoring, uptime

NixOS desktops (built with `mkNixOSDesktopConfig`, which adds niri/noctalia/zen-browser):

- `usul` — primary laptop (non-ZFS)
- `sonic` — family laptop, dual-user (non-ZFS)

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
- The rule is absolute outside `disko/`. It applies to option trees, to third-party settings DSLs (niri `action.*`, `animations.*.kind`), and to paths with interpolated keys (`certs.${domain}`, `users.${userName}`) alike.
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
- Use `lib.mkIf` to gate optional config.
- Use `lib.mkMerge`, `lib.optionalAttrs`, and `lib.optionals` to compose conditional pieces.
- For cross-platform Home Manager modules, guard platform-specific namespaces with `options.<path> ? <name>` or `lib.optionalAttrs`.

## Naming Conventions

- Repository option namespace: `homelab.*`
- Shared machine identity lives under `homelab.role`, `homelab.purpose`, `homelab.primaryUser`, and `homelab.networking`.
- Local module variables usually use `cfg` for the module config and `homelabCfg` for top-level repo config.
- Service modules typically live in `modules/services/<service>/` with `default.nix` plus `options.nix` and supporting files.
- Custom packages live in `nix/pkgs/<name>/default.nix` and are auto-discovered.

## Types, Defaults, And Option Design

- Prefer declarative options over ad hoc literals in machine configs.
- Add sane defaults where they are truly global; otherwise require explicit values.
- Use enums instead of free-form strings when the valid values are known.
- Keep shared schema in `modules/shared/options.nix`; keep platform-specific implementation in `modules/nixos/` or `modules/macos/`.

## Error Handling And Safety

- Prefer `assertions` with clear messages for invalid configuration combinations.
- Gate dependent services explicitly, for example requiring PostgreSQL or MongoDB when needed.
- Use `lib.mkIf` rather than partial config that silently misconfigures a service.
- For services not backed by upstream NixOS modules, set `isSystemUser = true;` and `group = "<name>";`.
- Allocate service UID/GID and ports by adding a slot to the allocation table, never by
  inventing a literal in a service module or by editing a row of the generated document.

## The Allocation Table And Its Document

`modules/shared/registry.nix` is the allocation table: the one place a port, a service
UID/GID or a public domain prefix is written. It is exposed read-only as
`homelab.registry`, the option defaults that hand out a port or a service id read their
slots there (the domain labels are still composed inline by the service modules, which
the next change in ADR-0001 moves), and `homelab.registryProblems` reports a number used
twice or landing on a slot someone else owns — as an assertion at activation and as a
`just test` evaluation. (docs/adr/0001)

`docs/service-registry.org` is that table's rendered document, not a second source of
truth. Each table in it sits between `# >>> generated: <name> >>>` and
`# <<< generated: <name> <<<` markers, and `just registry` rewrites those regions from
the table; the prose outside the markers is hand-owned and survives a regeneration.
`just test` step 6 compares the committed document with a fresh render and fails,
naming the disagreeing rows, so a table change that forgot the render cannot land.
`lib/registry-helpers.nix` walks the table into slot records and `lib/registry-docs.nix`
renders and diffs them; `scripts/registry-docs.sh` is their command line
(`print`, `check`, `render`).

In practice:

- Add an allocation by adding a slot to the table, run `just registry`, and commit the
  table and the document together.
- Do not edit a row inside a generated region. The gate fails on it, and the next render
  overwrites it.
- Read the document for orientation — why a number exists, which numbers this repo does
  not own — and the table for the number itself.

Two limits worth knowing before running the render:

- Regeneration happens in this checkout, never on a host. Evaluating a configuration
  cannot write a repo file, and a render that happened during evaluation would hide
  which side moved, so it stays a task someone runs — as with the snapshots in
  docs/adr/0006, its diff is the review.
- Both `check` and `render` reach the table the way `just test` does: by evaluating a
  host configuration and reading its `config.homelab.registry`. That needs the flake's inputs to
  evaluate, but it needs no secret. Nothing in this repo reads a `*.sops.yaml` value
  during evaluation — sops values are decrypted at activation, on a host holding the
  age key — so a `just registry` failure is a flake-evaluation failure, not a keyring
  problem, and the age key (macOS: `~/.config/sops/age/keys.txt`) is not involved.

## Secrets, Persistence, And ZFS

- Reference secrets through `config.sops.secrets."path/to/secret".path`.
- Do not commit plaintext credentials, tokens, or generated secret material.
- Use `lib/persistence-helpers.nix` for impermanence bind-mount persistence.
- Use `lib/systemd-helpers.nix` for permission-fixing oneshot services.
- Use `lib/zfs-options.nix` and existing ZFS dataset patterns when adding persisted service data.

## Comments And Documentation

- Keep the existing style of concise, high-signal comments.
- Add comments when the constraint is non-obvious, cross-platform, or operationally important.
- Prefer explaining why a rule exists, not narrating obvious syntax.

## Known Technical Debt

- OpenCloud is pinned to 4.0.8. A tested 7.x upgrade crash-looped NATS/JetStream against the existing on-disk state; test migration on a non-production instance before changing the image.
- Collabora is pinned to 26.04.2.1.1 because the custom container entrypoint requires `/bin/bash`, which newer images removed. Replace the shell-dependent wrapper before upgrading.
- The Arr module carries temporary nixflix compatibility workarounds for Prowlarr host validation/readiness and Seerr Jellyfin URL configuration. Remove them when upstream nixflix supports the current APIs.
- nixflix notification provisioning can fail when Sonarr/Radarr/Lidarr reject an existing notification update with HTTP 400. Preserve the existing notification-reset workaround until the updater reports API response bodies and handles schema changes.
- Actual Budget, Immich, Karakeep, and Seerr currently use packages from `nixpkgs-unstable` because the stable channel is behind or incompatible. Re-test and remove each override when stable catches up.
- `work-okta` cannot use several third-party Homebrew taps because of corporate Artifactory restrictions. Treat those casks/brews as blocked fallbacks and periodically re-check nixpkgs/HM and Artifactory availability.
- Fingerprint login does not unlock GNOME Keyring; password login remains the workaround on affected desktops.
- Zen uses `MOZ_LEGACY_PROFILES=1` as an upstream profile-pinning workaround. Re-evaluate after upstream fixes the profile behavior.
- Custom packages with manually maintained versions, such as `cgm-remote-monitor`, need an explicit release-tracking decision before being considered fully automated.

Do not treat normal `flake.lock` pinning, cache-preserving input decisions, or deliberate vendor/non-free printer plugins as technical debt by themselves.

## Policies Defined In CLAUDE.md

`CLAUDE.md` is the authoritative source for several repo policies that are easy to violate accidentally. Read it before touching these areas:

- **Binary caches / flake inputs** — inputs with their own cachix cache must not use `inputs.nixpkgs.follows`, and must be consumed via their `packages` attr, not their overlay.
- **Darwin / Homebrew** — nixpkgs and Home Manager are the default on `work-okta`; a Homebrew cask is a fallback that needs a `TECH DEBT:` comment naming the blocker.
- **Stylix** — one system-level source of truth (`modules/nixos/_stylix.nix`, `modules/macos/_stylix.nix`) propagating to HM. Servers gate GTK/Qt/KDE/GNOME targets off; removing those gates adds ~1 GB to every server closure.
- **Linux-only HM behavior** — gate `dconf`, fontconfig files, and dbus-dependent activation behind `lib.mkIf pkgs.stdenv.isLinux`.
- **Research routing** — use local Nix evaluation and authoritative upstream documentation for option schemas and package availability rather than guessing from training data.
- **Committing** — the agent commits after the user approves that change in that turn; pushing is the user's alone.

## Rule Files Checked

- Existing repo-specific agent guidance: `CLAUDE.md`
- Cursor rules: none found in `.cursor/rules/` or `.cursorrules`
- Copilot instructions: none found at `.github/copilot-instructions.md`

## Practical Workflow For Agents

- Read the nearest similar file before editing.
- Make the smallest change that preserves current architecture.
- Run narrow validation first, then broader validation if the change touches shared code.
- If you add or modify a service, verify registry assignments and dependency assertions,
  and run `just registry` when the allocation table changed.
- If you touch shared module plumbing, validate at least one Linux host and one Darwin host when relevant.
