# Fleet-wide check cost

Research for [#147](https://github.com/masood09/nix/issues/147), part of the Registry map [#145](https://github.com/masood09/nix/issues/145).

**Question.** What does a check that reads every host's evaluated config at once cost, and what can it see? That breaks into three parts:

1. Eval time and memory of a flake `checks` output that touches all `nixosConfigurations` (ixian included) plus `darwinConfigurations.work-okta`, against what `just test` / `./test-flake.sh` already spend.
2. Can that check run on `x86_64-linux` and still read the aarch64 and Darwin evaluations?
3. Can a per-host assertion see other hosts' Allocations without causing evaluation recursion?

## Answer

- **It is cheap if it reads only allocation-shaped options.** One `nix eval` that forces `users.users.*.uid`, `users.groups.*.gid` and the `networking.firewall` port lists for all 11 NixOS hosts plus work-okta takes **about 8 s and 1.2 GB RSS**. Today `./test-flake.sh` takes about 20 s.
- **Forcing every host's toplevel is a different cost.** Evaluating all 11 `system.build.toplevel.drvPath`s in one process takes **108 s and 10 GB RSS**. `nix flake check --no-build` already does nearly this (81 s, 8.1 GB). It runs whenever a `checks` output is checked that way, because it evaluates every `nixosConfigurations.*` toplevel regardless.
- **It can run on x86_64-linux.** The aarch64 hosts and work-okta evaluate with IFD disabled and no aarch64 or Darwin builder present. The single exception is ixian: on the current lock, any read of ixian's config forces one IFD, stylix's `base16-schemes`. That IFD is an **x86_64-linux** derivation, so it is fine on an x86_64 runner and would need a builder or cache hit anywhere else.
- **Cross-host reads only recurse on a real cycle.** One host's assertion can read another host's evaluated `users.users` with no recursion; mutual reads in both directions passed. Recursion occurs only when a host *defines* an allocation from another host's allocations and that host does the same back. The cost is the problem: every host's own eval (deploys, the ixian on-host build, the small aarch64 SSO box) would pay to evaluate the whole fleet. Per-host checks should therefore read Registry **data**, a plain attrset. The cross-host comparison of evaluated config belongs in one fleet-wide check.
- **What it cannot see** (details below):
  - dynamic UIDs (`uid = null`, e.g. qBittorrent's 990)
  - work-okta human UIDs, which nix-darwin does not declare today
  - work-okta's toplevel, which does not evaluate at the current lock. That failure exists now, and no existing check catches it.

## Measurements

Environment: x86_64-linux, 12 cores, 35 GB RAM, Nix 2.34.9, `system = x86_64-linux`, no `builders`, `extra-platforms` x86_64 variants only (`nix config show`). Branch base `5cf130e5`. Inputs were pre-fetched; every run used `--no-eval-cache`. Numbers come from `/usr/bin/env time -f '%e s %M KB'`, wall clock and max RSS. They are single runs, so read them as about ±10%.

### What exists today

| Command | Wall | Max RSS | What it forces |
|---|---|---|---|
| `./test-flake.sh` (all steps) | 19.9 s | 0.27 GB | `config.system.name` per host, in separate processes |
| `nix eval .#nixosConfigurations.<h>.config.system.name` (per host) | 1.4 to 1.9 s | 0.23 to 0.27 GB | almost nothing; no assertions, no module bodies |
| `nix flake check --no-build` | 81.5 s | 8.1 GB | every `nixosConfigurations.*` toplevel plus `packages.x86_64-linux.*` |

Step 4 of `test-flake.sh` (`test-flake.sh:47-56`) evaluates only `config.system.name`. That is effectively the host-name option, so **`just test` evaluates neither assertions nor most of the module tree, and it skips `darwinConfigurations` entirely**. Its 20 s is not a baseline for "every host evaluates".

### Per-host full evaluation (`config.system.build.toplevel.drvPath`, one process each)

| Host | Platform | Wall | Max RSS |
|---|---|---|---|
| accesscontrolsystem | aarch64-linux | 13.0 s | 1.06 GB |
| caretaker | x86_64-linux | 8.5 s | 0.88 GB |
| commrelay | aarch64-linux | 8.4 s | 0.86 GB |
| guild | x86_64-linux | 8.7 s | 0.86 GB |
| heartbeat | x86_64-linux | 25.8 s | 2.03 GB |
| meshcontrol | aarch64-linux | 22.9 s | 0.90 GB |
| mentat | x86_64-linux | 15.0 s | 1.42 GB |
| watchfulsystem | aarch64-linux | 8.3 s | 0.89 GB |
| usul | x86_64-linux | 28.6 s | 2.19 GB |
| sonic | x86_64-linux | 21.8 s | 1.65 GB |
| ixian (nixpkgs-unstable) | x86_64-linux | 16.7 s | 1.05 GB |
| work-okta | aarch64-darwin | **fails** after 4.1 s | 0.59 GB |

The sum is about 178 s sequentially, with a peak of 2.2 GB in any one process.

### One process over the fleet

Scratch expressions used `builtins.getFlake` on this checkout:

| Expression | Wall | Max RSS |
|---|---|---|
| All 11 NixOS hosts: `users.users.*.uid`, `users.groups.*.gid`, `networking.firewall.{allowedTCPPorts,allowedUDPPorts,allowed*PortRanges,interfaces}` | 7.9 s | 1.17 GB |
| Same, plus work-okta `users.users` / `users.knownUsers` | 8.0 s | 1.17 GB |
| All 11 NixOS hosts: `system.build.toplevel.drvPath` | 108.2 s | 10.2 GB |

The allocation-shaped read is about **14x faster and 9x smaller** than full toplevel evaluation. The reason is laziness: forcing `users.users` and firewall lists never touches the systemd units, `etc`, activation scripts or package closures that dominate toplevel eval. In one process, the full evaluation costs more memory than the per-host maximum, because nothing is freed between hosts (the evaluator heap only grows). Ten GB rules this shape out for small CI runners and for any fleet host.

The work-okta row adds about 0.1 s. Darwin's users module is tiny.

## Can it run on x86_64-linux and read aarch64 and Darwin?

Yes. Evaluating a NixOS or nix-darwin config for another platform is pure Nix evaluation: `nixpkgs.hostPlatform` (set per host with `lib.mkDefault` in each `hardware-configuration.nix`) only selects which derivations get *described*. The constraint is building. The Nix manual says IFD realises store paths during evaluation. With `allow-import-from-derivation = false`, "Nix throws an error when evaluating an expression that uses this feature, even when the required store object is readily available", and the default is `true` ([conf-file: allow-import-from-derivation](https://nix.dev/manual/nix/2.34/command-ref/conf-file.html)). A foreign-platform read is therefore safe exactly when it needs no IFD for a platform the runner cannot build.

Measured with `--option allow-import-from-derivation false`:

- **All four aarch64 hosts and every x86_64 host on stable:** the allocation read succeeds with IFD disabled. All seven aarch64 and x86_64 server evals above also ran here, with no aarch64 builder or binfmt configured.
- **work-okta:** `users.users` and `users.knownUsers` read fine with IFD disabled.
- **ixian:** *any* config read fails with IFD disabled: `cannot build '...base16-schemes-0-unstable-2026-01-15.drv^out' during evaluation`. The trace runs through stylix `release-26.05`'s `modules/regreet/nixos.nix` and its `mk-target.nix` `condition` while the module system computes `unmatchedDefns`. On nixpkgs-unstable, `programs.regreet` was renamed to `services.displayManager.regreet`, so the rename check forces stylix's palette condition, and that is an IFD. The derivation's `system` is `x86_64-linux` (`nix derivation show`). It is cached and builds on an x86_64 runner, so the check works there. It would not work on an aarch64-only or Darwin runner without a remote x86_64 builder or a substituter hit.

The flake's `checks` semantics also favour one x86_64 check that reads everything:

- `nix flake check` evaluates and builds only the current system's `checks.<system>.*`. It warns: "The check omitted these incompatible systems: aarch64-darwin, aarch64-linux. Use '--all-systems' to check all." (measured here, and documented under `--all-systems` in `nix flake check --help`).
- `nixosConfigurations` are not per-system, so `nix flake check` evaluates **all** of their toplevels on whatever machine runs it. That is the 81 s / 8 GB row.
- `darwinConfigurations` is an unknown output to `nix flake check`. It is listed ("checking flake output 'darwinConfigurations'") but never evaluated, which is why `flake check` passes while work-okta's toplevel fails.

The fleet Registry check should therefore be **one derivation under `checks.x86_64-linux`** whose *evaluation* reads every host's allocation-shaped options. It could be a `runCommand` that writes the generated listing, or a `pkgs.emptyFile` guarded by `assert`/`throw`. It should not be one check per system. With `nix build .#checks.x86_64-linux.registry`, it costs about 8 s / 1.2 GB. Under `nix flake check` it sits on top of the existing 81 s / 8 GB toplevel sweep, which the check itself does not cause.

## Can a per-host assertion see other hosts' Allocations without recursion?

Yes, as long as the read does not form a value cycle. It is expensive in the wrong place.

Mechanism: `specialArgs = {inherit inputs outputs;}` (`flake.nix`, all four builders) already passes the flake's own outputs into every module. A module on host A can read `outputs.nixosConfigurations.B.config.users.users`. Nix is lazy, so this is legal Nix, and the module system's fixpoint is per evaluation: A's `config` and B's `config` are separate fixpoints.

Experiment (`extendModules` on heartbeat and meshcontrol, IFD on):

- **Mutual assertions.** heartbeat asserts on meshcontrol's evaluated UIDs, and meshcontrol asserts on heartbeat's. Both evaluated, with no failed assertions, in 4.9 s / 0.69 GB. There is no recursion because neither `users.users` depends on `assertions`.
- **Cyclic definitions.** Each host sets `users.users.probe.uid = 4000 + length(other host's uids)`. The result is `error: infinite recursion encountered` while evaluating the option `users.users.probe.uid`. Any design where a host's *allocations* are computed from other hosts' *evaluated* allocations recurses the moment two hosts do it. A design where the "next free" number is computed from the fleet's evaluated config is one such design.

Recursion is not the reason to avoid per-host cross-reads; cost and blast radius are:

- Reading even allocation-shaped options of the other hosts adds about 8 s / 1.2 GB (the fleet row above) to **every** host's own evaluation. That includes `nixos-rebuild` on the host, ixian's on-host deploy build, and accesscontrolsystem, the small aarch64 SSO box that AGENTS.md already flags as OOM-prone.
- One host's broken eval breaks every other host's deploy. Today work-okta's toplevel fails and ixian needs IFD, so a server deploy would inherit both.

The shape that avoids both:

- **Registry as data.** A plain attrset (for example `lib/registry.nix`) imported by modules and by the check, with no `config` dependency. Per-host modules take their port and UID defaults from it, and per-host assertions check local config against it. Neither reads another host, so neither can recurse.
- **One fleet check** under `checks.x86_64-linux` that reads every host's evaluated options and compares them with the Registry for collisions and unallocated bindings. This check is the only place the fleet-wide cost is paid.

## What the fleet read can and cannot see

Can see, from evaluation alone, for every NixOS host:

- declared `users.users.*.uid` and `users.groups.*.gid`, including NixOS-static IDs (`ids.nix`) and the `nixbld*` 30001+ block. The NixOS hosts show 41 to 70 users and 31 to 53 groups.
- firewall `allowedTCPPorts`, `allowedUDPPorts`, port ranges, and per-interface openings. Heartbeat has openings on `enp1s0f1`, `podman+`, `podman0` and `tailscale0`.

Cannot see:

- **Dynamic IDs.** Users with `uid = null` get their ID at activation time. qBittorrent on heartbeat is absent from the evaluated UID map, as `docs/service-registry.org` notes. Named exceptions are the only way to cover these, which matches the map's settled decision.
- **work-okta human UIDs.** work-okta's `users.users` holds `masood.ahmed`, but `uid` has no value defined (accessing it throws), and `users.knownUsers = []`. nix-darwin's `users.knownUsers` is documented as the "List of users owned and managed by nix-darwin... Don't add the admin user" (nix-darwin option docs, via mcp-nixos). The admin user's UID is macOS's, not the configuration's. For work-okta to "participate for human UIDs" as the map wants, the Registry must *state* that UID, and Darwin evaluation can only cross-check it if it is declared.
- **work-okta's full system.** `darwinConfigurations.work-okta.system.drvPath` fails at the current lock with `function 'anonymous lambda' called with unexpected argument 'cfg'`. The error is in zen-browser-flake `package.nix`, reached from `home-manager.users."masood.ahmed".programs.zen-browser.finalPackage`. Pure flake evaluation does not depend on the evaluating machine, so this should fail on the Mac too, but that was not verified there. No current check sees it: `test-flake.sh` skips Darwin, and `nix flake check` does not evaluate `darwinConfigurations`. A Registry check that reads only `users.*` on work-okta is unaffected.
- **Bound ports that are not firewall openings.** Services listening on localhost or a Tailscale/Podman interface, and upstream `services.*.port` values, are not in the firewall lists. That is the coverage-check question the map leaves open, which also waits on bound-port discoverability.

## Sources

- This repo:
  - `flake.nix` (builders, `specialArgs`, `systems`)
  - `test-flake.sh` (step 4)
  - `justfile` (`test`, `preflight`)
  - `machines/*/hardware-configuration.nix` (`nixpkgs.hostPlatform`)
  - `docs/service-registry.org` (qBittorrent dynamic UID)
- Nix 2.34 manual: [conf-file, `allow-import-from-derivation`](https://nix.dev/manual/nix/2.34/command-ref/conf-file.html) (default `true`; `false` errors even when the store object exists); [Import From Derivation](https://nix.dev/manual/nix/latest/language/import-from-derivation.html) ("evaluation will be paused, the corresponding store object realised, and then evaluation resumed").
- `nix flake check --help` (Nix 2.34.9): evaluation checks list, including `nixosConfigurations.name.config.system.build.toplevel`, and `--all-systems`.
- nix-darwin option `users.knownUsers` (mcp-nixos, darwin source).
- Measurements: the scratch Nix expressions described above (`builtins.getFlake` plus `lib.mapAttrs` over `nixosConfigurations`, and `extendModules` for the recursion probe), run on 2026-11-30.
