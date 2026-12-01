# AGENTS.md

This repository is a multi-machine Nix Flake for a homelab: NixOS servers, NixOS desktops, a NixOS HTPC, and one macOS machine, managed with `home-manager`, `nix-darwin`, `disko`, `sops-nix`, ZFS, and impermanence.

This is the single agent guide for `/home/masoodahmed/code/nix`. `CLAUDE.md` only points here; put new agent guidance in this file, or in a `docs/agents/` file that it points to when only some tasks need it.

## Agent Skills

- **Issue tracker**: issues and specs live as GitHub issues in `masood09/nix`, operated with the `gh` CLI. See `docs/agents/issue-tracker.md`.
- **Triage labels**: one label per canonical role: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.
- **Domain docs**: single-context: `GLOSSARY.md` at the repo root plus `docs/adr/`. See `docs/agents/domain.md`.

## Task Docs

Read the matching doc before starting the task:

- **Registry**: adding, moving or removing a service, port, UID or GID; migrating a module onto the Registry; or fixing a Registry check failure → `docs/agents/registry.md`.
- **Dependencies**: adding, bumping or re-pointing a flake input (including `follows` and binary caches), choosing where a package comes from, changing where a flake input's module is imported or disabled, or changing the LiteLLM image pin → `docs/agents/dependencies.md`.
- **Tech debt**: updating a flake input, or changing a pinned image or package version, a package taken from `nixpkgs-unstable`, a Homebrew cask or tap, or a compatibility workaround → `docs/agents/tech-debt.md`. A workaround for an upstream bug, lag or restriction with a removal condition gets an entry there naming that condition, added with the workaround and deleted with it. Normal `flake.lock` pinning, cache-preserving input decisions, and deliberate vendor/non-free printer plugins are not tech debt by themselves.
- **Stylix**: touching Stylix settings or targets, or anything that could pull GUI packages into a server closure → `docs/agents/stylix.md`.
- **Darwin**: adding a package to `work-okta` or reaching for Homebrew → `docs/agents/darwin.md`.

## Layout

- Entry point: `flake.nix`; the builders are listed under Machines.
- Machine definitions: `machines/<name>/`. Each has `default.nix` and `hardware-configuration.nix`; every machine except `work-okta` and `nixiso` also has `_config.nix`, `_networking.nix`, `_secrets.nix`, `secrets.sops.yaml`, `install.org`, and often a `disko/` directory.
- Shared modules: `modules/nixos/`, `modules/home-manager/` (programs as `_<name>.nix` files in `programs/`), `modules/macos/`.
- Cross-platform option schemas imported by both NixOS and Darwin: `modules/shared/`.
- Service modules: `modules/services/<service>/` (`default.nix` plus `options.nix` and supporting files). Custom NixOS service modules with no upstream module: `nix/services/`.
- Custom packages: `nix/pkgs/<name>/default.nix` (auto-discovered); overlays: `nix/overlays/`.
- Shared helpers: `lib/`, including the Registry files (see `docs/agents/registry.md`), `fleet.nix` (every host's builder and modules, and the stamp-pinned set `just eval-diff` compares), `persistence-helpers.nix` (impermanence bind-mount guard), `systemd-helpers.nix` (`mkPermissionService`), and `zfs-options.nix` (ZFS dataset option builder).
- Operational docs: `docs/*.org` (architecture, backup, firmware, secrets rotation, inventory, desktop, zen).

## Agent Priorities

- Make minimal, local changes that copy the adjacent module's structure.
- Preserve cross-platform behavior: NixOS and Darwin share some option schemas but not all implementations.
- Reference secrets through `sops-nix` secret paths; plaintext credentials, tokens, and generated secret material stay out of the repo.

## Validating A Change

`justfile` holds the commands (`just` lists them). Run the narrowest check that exercises the change first:

- Machine-only change: evaluate or build that machine, e.g. `nix eval .#nixosConfigurations.heartbeat.config.system.name` or `nix build .#nixosConfigurations.heartbeat.config.system.build.toplevel`.
- Service module change: evaluate or build a machine that enables the service.
- Shared module change: `just preflight` plus at least one affected host, ixian too when the module must also work on unstable, and `work-okta` when it is cross-platform.
- Moving or changing a port, UID or GID: `just eval-diff <host>` for each host that enables the service; it compares the collected ports and ids and the host's whole system derivation (see `docs/agents/registry.md`).
- Flake wiring change: `just test`.
- Installer change: `just build-iso`.

`just preflight` is the standard local gate: format check, lint, and the Registry tests, table check and stale-listing check, with no auto-fix. `just test` evaluates every NixOS host to its toplevel so assertions run, plus Registry coverage and the option check across the fleet, the eval-diff revision stamp pin, sops and lock drift; it takes a few minutes and does not cover Darwin.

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

- `work-okta` — the sole macOS machine

Other:

- `nixiso` — minimal installer ISO, built directly by `nixpkgs.lib.nixosSystem` in `flake.nix`

## Nix Style

- Formatting is `alejandra` via `nix fmt`; linting is `statix`.
- Keep files ASCII unless the file already uses Unicode and there is a good reason.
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

## Modules

- Files prefixed with `_` are private/internal helpers, such as `_config.nix` or `_networking.nix`.
- In machine `default.nix` files, keep local machine imports together, then shared module directories.
- In module directories, import submodules unconditionally and gate behavior inside each module. Keep `imports` independent of `config` and `pkgs`; depending on them can trigger module recursion.
- Use `let` bindings for `cfg = ...`, `homelabCfg = config.homelab`, and other repeated expressions.
- Use `lib.mkIf` to gate optional config whose options always exist, so a disabled or partial service is never half-configured; compose conditional pieces with `lib.mkMerge`, `lib.optionalAttrs`, and `lib.optionals`.
- Add defaults only where they are truly global; otherwise require explicit values. Use enums when the valid values are known.
- Gate dependent services explicitly with assertions, for example requiring PostgreSQL or MongoDB when needed.

### Options And Identity

- Repository option namespace: `homelab.*`
- Shared machine identity lives under `homelab.role` (`server`, `desktop`, or `htpc`), `homelab.purpose`, `homelab.primaryUser`, and `homelab.networking`, defined in `modules/shared/options.nix`. The exception is `homelab.primaryUser.userId`, which is NixOS-only (`modules/nixos/default.nix`).
- Keep shared schema in `modules/shared/options.nix`; keep platform-specific implementation in `modules/nixos/` or `modules/macos/`.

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

### Cross-Platform Home Manager Modules

- When a shared HM module writes to an option namespace that exists only on one platform (or only on desktops), guard the `config` block with `lib.optionalAttrs (options.<path> ? <name>)`. `optionalAttrs` evaluates at the Nix language level and returns `{}`, so no definition is registered. `lib.mkIf` is the wrong tool here: it still registers a conditional definition, which fails with "option does not exist" when the namespace is absent. Canonical example: `modules/home-manager/programs/zen/`.
- Even when a namespace exists on both platforms, gate Linux-only writes (`dconf`, `xdg.configFile."fontconfig/..."`, the `bubblewrap` package, dbus-dependent activation) behind `lib.mkIf pkgs.stdenv.isLinux`. macOS uses Core Text / Keychain / `sandbox-exec`, so these either no-op or leave dead config in `~/.config/`.

## Persistence Model

- ZFS machines: ephemeral root via ZFS rollback to a blank snapshot; persistent data in `/nix/persist`.
- Non-ZFS machines (usul, sonic, caretaker, ixian): tmpfs root wiped on reboot, LUKS-encrypted ext4 at `/nix`, persistent data in `/nix/persist`.
- Users are immutable (`mutableUsers = false`, passwords via sops).
- Services that manage their own ZFS dataset bypass impermanence bind-mounts entirely.
- The guard in `lib/persistence-helpers.nix` handles every case with one condition: `impermanence && !isRootZFS && !zfsEnable`.
- Import it as `persistenceHelpers = import ../../../lib/persistence-helpers.nix {inherit lib;};`.

## Secrets

- sops-nix with age encryption; per-machine keys in `.sops.yaml`.
- Shared secrets: `secrets/secrets.sops.yaml`; machine-specific: `machines/<name>/secrets.sops.yaml`.
- Reference secrets through `config.sops.secrets."path/to/secret".path`.
- macOS key location: `~/.config/sops/age/keys.txt`.

## Research And Tool Routing

Pick the right tool for the problem yourself; the user shouldn't have to name it. MCP servers come from LiteLLM's MCP gateway on mentat (`machines/mentat/_mcp.nix`); in Claude Code their tools are named `mcp__plugin_claude-code-home-manager_litellm__<server>-<tool>`.

- **Option schema / type / default, and which version a channel carries now** → `nixos-nix` (mcp-nixos): `action: "search"` with `type: "options"` or `"packages"`, `source` (`nixos`, `home-manager`, `darwin`, …) and `channel`. For this flake's exact revisions, `nix eval` against the locked input stays authoritative.
- **Package version history / the nixpkgs commit that had a version** → `nixos-nix_versions` (NixHub, which lags; confirm a "latest" with `nixos-nix` search).
- **Fleet health, logs, metrics, alert state** → the `grafana-*` tools (read-only: Loki, Prometheus, alert rules, dashboards) instead of SSH. They don't wake ixian; SSH does.
- **Home Assistant states, history, logs, automation traces and config** → the `homeassistant-*` tools (read-only) instead of SSH and `podman exec` on heartbeat. Changing automations still goes through `automations.yaml` with a backup; `homeassistant_admin` is not granted to agents.
- **When the `grafana-*` or `homeassistant-*` tools are absent**: they are switched off by default in this repo to keep their tool lists out of context. Ask the user to enable the server with `/mcp` for the task. For logs alone, `logcli` on usul tunnels to Loki on heartbeat with no credentials (`logcli query '{host="commrelay", level="error"}' --since=1h`). Leave ixian unprobed unless the task is about ixian, since SSH wakes it.
- **GitHub repos, issues, PRs and Actions runs** → the `github-*` tools (read-only, public repositories) or `gh`.
- **Web search and reading a page** → `searxng-searxng_web_search` and `searxng-web_url_read` (home SearXNG on heartbeat). URL reading refuses internal addresses by design.
- **Idiomatic examples, manual prose, third-party flake usage patterns** → the upstream repo or docs (context7 is not set up).
- **Fast-moving flake inputs** (niri, noctalia, llm-agents, zen-browser, betterfox) → fetch the upstream repo, since cached documentation may lag the flake input.
- **Anything in this repo** → local file inspection tools.

## Comments

Comment where the constraint is non-obvious, cross-platform, or operationally important, and say why the rule exists.
