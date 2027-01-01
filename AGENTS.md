# AGENTS.md

Multi-machine homelab Nix flake: NixOS servers, desktops and an HTPC, plus one macOS host; home-manager, nix-darwin, disko, sops-nix, ZFS, impermanence.

Sole agent guide (`CLAUDE.md` points here). Guidance for every task goes here; guidance for some tasks goes in `docs/agents/`, pointed to from Task Docs.

## Agent Skills

- **Issue tracker**: GitHub issues in `masood09/nix` via `gh` → `docs/agents/issue-tracker.md`.
- **Triage labels** → `docs/agents/triage-labels.md`.
- **Domain docs**: `GLOSSARY.md`, `docs/adr/` → `docs/agents/domain.md`.

## Task Docs

Read before starting:

- **Registry**: adding, moving or removing a service, port, UID or GID; migrating a module onto the Registry; fixing a Registry check failure → `docs/agents/registry.md`.
- **Dependencies**: adding, bumping or re-pointing a flake input (incl. `follows`, binary caches); choosing a package's source; changing where an input's module is imported or disabled; the LiteLLM image pin; a rule in `renovate.json` → `docs/agents/dependencies.md`.
- **Tech debt**: updating a flake input; changing a pinned image or version, a `nixpkgs-unstable` package, a Homebrew cask or tap, or a compatibility workaround → `docs/agents/tech-debt.md`. Every upstream workaround with a removal condition gets an entry there naming it, added and removed with the workaround. Plain `flake.lock` pins, cache-preserving input choices and deliberate non-free printer plugins don't count.
- **Stylix**: Stylix settings or targets, or anything that could pull GUI packages into a server closure → `docs/agents/stylix.md`.
- **Darwin**: packages on `work-okta`, Homebrew → `docs/agents/darwin.md`.
- **CI**: changing a workflow, guild's binary cache, its keys, or who can reach it → `docs/agents/ci.md`.
- **Public hygiene**: anything written into GitHub (issue or PR body, comment, log excerpt, inventory) or an address or identity added to a tracked file → `docs/agents/issue-tracker.md` (Public hygiene).

## Layout

- `machines/<name>/`: per host; `_config.nix` holds its `homelab.*` settings (`work-okta`: `default.nix`). `_`-prefixed files are private helpers.
- `modules/{nixos,home-manager,macos}/`: shared modules per platform; `modules/shared/`: option schemas used by NixOS and Darwin.
- `modules/services/<service>/`: service modules. `nix/services/`: modules for services with no upstream module.
- `nix/pkgs/<name>/`: custom packages, auto-discovered.
- `lib/`: helpers, incl. the Registry files and `fleet.nix` (each host's builder and modules).
- `docs/*.org`: runbooks and architecture.

## Priorities

- Minimal, local changes copying the adjacent module's structure.
- Preserve cross-platform behavior: NixOS and Darwin share some schemas, not all implementations.

## Validating

Commands are in `justfile`. Run the narrowest check first:

- Machine change: eval or build it (`nix build .#nixosConfigurations.<host>.config.system.build.toplevel`).
- Service module: eval or build a host that enables it.
- Shared module: `just preflight` plus one affected host; also ixian if it must work on unstable, `work-okta` if cross-platform.
- Port, UID or GID change: `just eval-diff <host>` per host enabling the service (see `docs/agents/registry.md`).
- Flake wiring: `just test`. Installer: `just build-iso`.
- Attic or the PostgreSQL module: `just vm-test` (a minute; starts Attic in a VM and uses it).
- ixian's sim mode, console-mode, the wheel or controller listeners: `just test-sim` (fake input events, and the real controller script under a simulated clock; about half a minute; `just test` runs it).

`just ci`: how the latest CI run is going.

`just preflight`: format check, lint (Nix and workflows), Registry tests, table and stale-listing checks, privacy check; no auto-fix. `just test` (minutes): every NixOS host's toplevel evaluated so assertions run, fleet-wide Registry coverage and option check, sops, Renovate config (the real bot in dry-run; needs the network), lock drift. Darwin not covered.

`just hooks` enables the tracked hooks in `git-hooks/` (a clone carries the files, not the `core.hooksPath` setting). The pre-push hook runs `just preflight` — not `just test` — and preflight checks the working tree, not the commits being pushed, so commit what you mean to push for a result that matches; `git push --no-verify` bypasses it. The commit-msg hook enforces the message rules below and names the one that failed, passing the messages Git writes itself (merge, revert, reapply, fixup, squash); `git commit --no-verify` bypasses it.

### Deploying Is The User's

`just deploy`, `just machine=<name> deploy`, `darwin-rebuild switch` and `nixos-rebuild switch` are run by the user, who watches output and picks when to apply. Deploy only when asked in that turn.

## Commits

Conventional Commits: `<type>(<scope>): <summary>`, blank line, detailed body.

```
feat(litellm): fall back from heavy to light while ixian is gaming

model-router answers 503 at once while console-mode holds Strata, so
heavy now falls back to heartbeat's Gemma instead of failing for the
whole gaming session. Named Qwen sizes keep no fallback: asking for a
size means that size, and a silent downgrade would hide the switch.
```

- Types: `feat` (adds capability), `fix` (corrects behavior), `refactor`, `chore`, `docs`, `perf`, `test`.
- Scope: the service (`litellm`), shared module or helper (`stylix`, `persistence-helpers`), or machine (`heartbeat`) for host-local changes.
- Summary: imperative, lowercase, no trailing period, 72 chars max.
- Body: why, and the operational constraint (what breaks on revert), not a diff narration. Always present.
- No attribution: no AI or co-author trailer and no authored email address anywhere in the message. 52 commits made before this rule carry them; new ones do not.
- One commit per logical change; service wiring, secrets, DNS records and docs-only policy go in separate commits.

### Approval

On a feature branch, commit, push and open the pull request yourself once checks pass and the change is reviewed. On `main`, propose the split and summary lines, and ask before committing and again before pushing. Merging is the user's.

## Reviews

Review a change under 50 lines yourself, in one pass, against `CODING_STANDARDS.md` and the ticket; generated files don't count. A larger one gets the code-review skill's two agents, with `git diff main` as the diff, so that uncommitted work is included. An agent harness without subagents makes two passes instead: the standards, then the ticket.

## Machines

- Servers (`mkNixOSConfig`): `accesscontrolsystem` (Authentik SSO), `caretaker` (DNS, Tailscale), `commrelay` (Matrix, monitoring), `guild` (CI/CD, binary cache), `heartbeat` (NAS, primary services), `meshcontrol` (Headscale), `mentat` (secondary DNS, LiteLLM gateway), `watchfulsystem` (monitoring, uptime).
- Desktops (`mkNixOSDesktopConfig`, adds niri/noctalia/zen-browser): `usul` (primary laptop), `sonic` (family laptop, two users).
- HTPC (`mkNixOSUnstableConfig`): `ixian`, `role = "htpc"`, Gamescope/Steam and AI inference. Sole nixpkgs-unstable host (Jovian needs it), so shared modules must evaluate on stable and unstable.
- Darwin (`mkDarwinConfig`): `work-okta`.
- `nixiso`: installer ISO, `nixpkgs.lib.nixosSystem` in `flake.nix`.

## Nix Style

- `alejandra` (`nix fmt`) and `statix`. ASCII unless the file already needs Unicode.
- Fully nested attribute sets: `services = { greetd = { enable = true; }; };`. Absolute outside disko, including settings DSLs (`action = { close-window = {}; };`) and interpolated keys (`certs = { ${domain} = {...}; };`).
- Disko layouts (`modules/nixos/disko/`, `machines/*/disko/`) are exempt: `disk.root` / `zpool.rpool` follow upstream idiom.

## Modules

- Import submodules unconditionally; gate behavior inside each. `imports` must not depend on `config` or `pkgs` (module recursion).
- Gate optional config with `lib.mkIf` so a disabled service is never half-configured; compose with `lib.mkMerge`, `lib.optionalAttrs`, `lib.optionals`.
- Gate dependent services with assertions (e.g. requires PostgreSQL).
- Options live under `homelab.*`. Shared schema (identity: `role`, `purpose`, `primaryUser`, `networking`) in `modules/shared/options.nix`; implementations in `modules/nixos/` or `modules/macos/`. Exception: `homelab.primaryUser.userId` is NixOS-only (`modules/nixos/default.nix`).

### Cross-Platform Home Manager

- Writing to a namespace that exists on only one platform (or only on desktops): wrap `config` in `lib.optionalAttrs (options.<path> ? <name>)`, which returns `{}` and registers nothing. `lib.mkIf` still registers a definition and fails with "option does not exist". Example: `modules/home-manager/programs/zen/`.
- Linux-only writes (`dconf`, `xdg.configFile."fontconfig/..."`, `bubblewrap`, dbus activation) go behind `lib.mkIf pkgs.stdenv.isLinux` even when the namespace exists on both; on macOS they no-op or leave dead config.

## Persistence And Secrets

- ZFS hosts roll root back to a blank snapshot; non-ZFS hosts (usul, sonic, caretaker, ixian) use a tmpfs root and LUKS ext4 at `/nix`. Persistent data: `/nix/persist`.
- Services with their own ZFS dataset skip impermanence bind-mounts. `lib/persistence-helpers.nix` covers every case: `impermanence && !isRootZFS && !zfsEnable`.
- Users are immutable (`mutableUsers = false`, passwords via sops).
- Secrets: sops-nix with age; shared in `secrets/`, per host in `machines/<name>/secrets.sops.yaml`; macOS age key at `~/.config/sops/age/keys.txt`. Reference via `config.sops.secrets."path".path`; plaintext credentials, tokens and generated secrets stay out of the repo.

## Tool Routing

MCP servers come from LiteLLM's gateway on mentat (`machines/mentat/_mcp.nix`).

- **Option schema, type, default, a channel's current version** → `nixos-nix`. For this flake's locked revisions, `nix eval` is authoritative.
- **Version history, which nixpkgs commit had a version** → `nixos-nix_versions` (NixHub lags; confirm "latest" with `nixos-nix`).
- **Fleet health, logs, metrics, alerts** → `grafana-*` (read-only), not SSH, which wakes ixian.
- **Home Assistant state, history, logs, traces, config** → `homeassistant-*` (read-only), not SSH/`podman exec` on heartbeat. Automation changes go through `automations.yaml` with a backup.
- **`grafana-*`/`homeassistant-*` missing**: off by default here to save context; ask the user to enable via `/mcp`. Logs only: `logcli` on usul tunnels to heartbeat's Loki, no credentials (`logcli query '{host="commrelay", level="error"}' --since=1h`). Leave ixian alone unless the task is about it.
- **Web search, reading a page** → `searxng-searxng_web_search`, `searxng-web_url_read` (refuses internal addresses).
- **Fast-moving inputs** (niri, noctalia, llm-agents, zen-browser, betterfox) → the upstream repo; cached docs lag.

## Comments

Only where the constraint is non-obvious, cross-platform or operational; say why.
