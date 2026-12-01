# AGENTS.md

This repository is a multi-machine Nix Flake for a homelab: NixOS servers, NixOS desktops, a NixOS HTPC, and one macOS machine, managed with `home-manager`, `nix-darwin`, `disko`, `sops-nix`, ZFS, and impermanence.

This is the single agent guide; `CLAUDE.md` only points here. Guidance every task needs goes here; guidance only some tasks need goes in a `docs/agents/` file with a pointer under Task Docs.

## Agent Skills

- **Issue tracker**: GitHub issues in `masood09/nix` via `gh`. See `docs/agents/issue-tracker.md`.
- **Triage labels**: see `docs/agents/triage-labels.md`.
- **Domain docs**: `GLOSSARY.md` plus `docs/adr/`. See `docs/agents/domain.md`.

## Task Docs

Read the matching doc before starting the task:

- **Registry**: adding, moving or removing a service, port, UID or GID; migrating a module onto the Registry; or fixing a Registry check failure → `docs/agents/registry.md`.
- **Dependencies**: adding, bumping or re-pointing a flake input (including `follows` and binary caches), choosing where a package comes from, changing where a flake input's module is imported or disabled, or changing the LiteLLM image pin → `docs/agents/dependencies.md`.
- **Tech debt**: updating a flake input, or changing a pinned image or package version, a package taken from `nixpkgs-unstable`, a Homebrew cask or tap, or a compatibility workaround → `docs/agents/tech-debt.md`. A workaround for an upstream bug, lag or restriction with a removal condition gets an entry there naming that condition, added with the workaround and deleted with it. Normal `flake.lock` pinning, cache-preserving input decisions, and deliberate vendor/non-free printer plugins are not tech debt by themselves.
- **Stylix**: touching Stylix settings or targets, or anything that could pull GUI packages into a server closure → `docs/agents/stylix.md`.
- **Darwin**: adding a package to `work-okta` or reaching for Homebrew → `docs/agents/darwin.md`.

## Layout

- `machines/<name>/`: `default.nix`, `hardware-configuration.nix`, and (except `work-okta` and `nixiso`) `_config.nix` with the host's `homelab.*` settings, `_networking.nix`, `_secrets.nix`, `secrets.sops.yaml`, `install.org`, often `disko/`.
- `modules/{nixos,home-manager,macos}/`: shared modules per platform; `modules/shared/`: option schemas imported by both NixOS and Darwin.
- `modules/services/<service>/`: service modules (`default.nix`, `options.nix`, supporting files). `nix/services/`: custom NixOS modules for services with no upstream module.
- `nix/pkgs/<name>/`: custom packages, auto-discovered; `nix/overlays/`.
- `lib/`: shared helpers, including the Registry files, `fleet.nix` (every host's builder and modules, and the stamp-pinned set `just eval-diff` compares), `persistence-helpers.nix`, `systemd-helpers.nix` (`mkPermissionService`), `zfs-options.nix`.
- `docs/*.org`: operational docs (architecture, backup, firmware, secrets rotation, inventory, desktop, zen).

## Agent Priorities

- Make minimal, local changes that copy the adjacent module's structure.
- Preserve cross-platform behavior: NixOS and Darwin share some option schemas but not all implementations.

## Validating A Change

`justfile` holds the commands. Run the narrowest check that exercises the change first:

- Machine-only change: evaluate or build that machine (`nix build .#nixosConfigurations.<host>.config.system.build.toplevel`).
- Service module change: evaluate or build a machine that enables the service.
- Shared module change: `just preflight` plus at least one affected host, ixian too when the module must also work on unstable, and `work-okta` when it is cross-platform.
- Moving or changing a port, UID or GID: `just eval-diff <host>` for each host that enables the service; it compares the collected ports and ids and the host's whole system derivation.
- Flake wiring change: `just test`.
- Installer change: `just build-iso`.

`just preflight` is the standard local gate: format check, lint, and the Registry tests, table check and stale-listing check, with no auto-fix. `just test` evaluates every NixOS host to its toplevel so assertions run, plus Registry coverage and the option check across the fleet, the eval-diff revision stamp pin, sops and lock drift; it takes a few minutes and does not cover Darwin.

### Deployment Is Not An Agent Action

`just deploy`, `just machine=<name> deploy`, `darwin-rebuild switch`, and `nixos-rebuild switch` are **user-run commands**. Stop at `just preflight` and hand back, so the user can watch the output and choose when to apply. Run a deploy command only when the user explicitly asks for it in that turn.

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

After making and validating a change, propose the commit split and each summary line, and ask. Once approved, stage and commit it yourself. Approval covers only the changes it was asked about: a request to change configuration is not approval to commit it, and later changes need their own approval. Pushing needs its own approval too.

## Machines

- Servers (`mkNixOSConfig`): `accesscontrolsystem` (Authentik SSO), `caretaker` (DNS, Tailscale), `commrelay` (Matrix, monitoring), `guild` (CI/CD, binary cache), `heartbeat` (NAS, primary services), `meshcontrol` (Headscale), `mentat` (secondary DNS, LiteLLM gateway), `watchfulsystem` (monitoring, uptime).
- Desktops (`mkNixOSDesktopConfig`, which adds niri/noctalia/zen-browser): `usul` (primary laptop), `sonic` (family laptop, dual-user).
- HTPC (`mkNixOSUnstableConfig`): `ixian`, `role = "htpc"`, Gamescope/Steam console and AI inference. The only host on nixpkgs-unstable, because Jovian requires it, so shared modules must evaluate on both stable and unstable.
- Darwin (`mkDarwinConfig`): `work-okta`, the sole macOS machine.
- `nixiso`: minimal installer ISO, built directly by `nixpkgs.lib.nixosSystem` in `flake.nix`.

## Nix Style

- Formatting is `alejandra` via `nix fmt`; linting is `statix`. Keep files ASCII unless the file already uses Unicode for a good reason.
- Write fully nested attribute sets for nested config: `services = { greetd = { enable = true; }; };`. The rule is absolute outside disko layouts: it covers every top-level option tree, third-party settings DSLs (`action = { close-window = {}; };`), and interpolated keys (`certs = { ${domain} = {...}; };`).
- Disko layouts (`modules/nixos/disko/`, `machines/*/disko/`) are the one exemption: `disk.root` / `zpool.rpool` match upstream disko idiom.

## Modules

- Files prefixed with `_` are private helpers, such as `_config.nix` or `_networking.nix`.
- In machine `default.nix` files, keep local machine imports together, then shared module directories.
- In module directories, import submodules unconditionally and gate behavior inside each module. Keep `imports` independent of `config` and `pkgs`; depending on them can trigger module recursion.
- Bind `cfg` to the module's config and `homelabCfg = config.homelab`.
- Gate optional config with `lib.mkIf` so a disabled service is never half-configured; compose conditional pieces with `lib.mkMerge`, `lib.optionalAttrs`, and `lib.optionals`.
- Gate dependent services with assertions, for example requiring PostgreSQL or MongoDB.
- Repo options live under `homelab.*`. Machine identity is `homelab.role` (`server`, `desktop`, or `htpc`), `homelab.purpose`, `homelab.primaryUser`, and `homelab.networking`, in `modules/shared/options.nix`; `homelab.primaryUser.userId` is NixOS-only (`modules/nixos/default.nix`). Shared schema stays in `modules/shared/`; platform implementations stay in `modules/nixos/` or `modules/macos/`.

### Cross-Platform Home Manager Modules

- When a shared HM module writes to an option namespace that exists only on one platform (or only on desktops), guard the `config` block with `lib.optionalAttrs (options.<path> ? <name>)`. `optionalAttrs` evaluates at the Nix language level and returns `{}`, so no definition is registered. `lib.mkIf` is the wrong tool here: it still registers a conditional definition, which fails with "option does not exist" when the namespace is absent. Canonical example: `modules/home-manager/programs/zen/`.
- Even when a namespace exists on both platforms, gate Linux-only writes (`dconf`, `xdg.configFile."fontconfig/..."`, the `bubblewrap` package, dbus-dependent activation) behind `lib.mkIf pkgs.stdenv.isLinux`. macOS uses Core Text / Keychain / `sandbox-exec`, so these either no-op or leave dead config in `~/.config/`.

## Persistence And Secrets

- ZFS machines: ephemeral root via ZFS rollback to a blank snapshot. Non-ZFS machines (usul, sonic, caretaker, ixian): tmpfs root wiped on reboot, LUKS-encrypted ext4 at `/nix`. Both keep persistent data in `/nix/persist`.
- Services that manage their own ZFS dataset bypass impermanence bind-mounts entirely. `lib/persistence-helpers.nix` guards every case with one condition: `impermanence && !isRootZFS && !zfsEnable`.
- Users are immutable (`mutableUsers = false`, passwords via sops).
- Secrets are sops-nix with age; per-machine keys in `.sops.yaml`; shared secrets in `secrets/secrets.sops.yaml`, machine secrets in `machines/<name>/secrets.sops.yaml`. Reference them through `config.sops.secrets."path/to/secret".path` (the age key on macOS is `~/.config/sops/age/keys.txt`); plaintext credentials, tokens, and generated secret material stay out of the repo.

## Research And Tool Routing

Pick the tool yourself; the user shouldn't have to name it. MCP servers come from LiteLLM's MCP gateway on mentat (`machines/mentat/_mcp.nix`).

- **Option schema, type, default, and which version a channel carries** → `nixos-nix` (mcp-nixos) search. For this flake's exact revisions, `nix eval` against the locked input stays authoritative.
- **Package version history, the nixpkgs commit that had a version** → `nixos-nix_versions` (NixHub lags; confirm a "latest" with `nixos-nix`).
- **Fleet health, logs, metrics, alert state** → the `grafana-*` tools (read-only) instead of SSH. They don't wake ixian; SSH does.
- **Home Assistant states, history, logs, automation traces and config** → the `homeassistant-*` tools (read-only) instead of SSH and `podman exec` on heartbeat. Changing automations still goes through `automations.yaml` with a backup; `homeassistant_admin` is not granted to agents.
- **When the `grafana-*` or `homeassistant-*` tools are absent**: they are switched off by default in this repo to keep their tool lists out of context. Ask the user to enable the server with `/mcp` for the task. For logs alone, `logcli` on usul tunnels to Loki on heartbeat with no credentials (`logcli query '{host="commrelay", level="error"}' --since=1h`). Leave ixian unprobed unless the task is about ixian, since SSH wakes it.
- **Web search and reading a page** → `searxng-searxng_web_search` and `searxng-web_url_read` (home SearXNG). URL reading refuses internal addresses by design.
- **Fast-moving flake inputs** (niri, noctalia, llm-agents, zen-browser, betterfox) → the upstream repo, since cached documentation lags the flake input.

## Comments

Comment where the constraint is non-obvious, cross-platform, or operationally important, and say why the rule exists.
