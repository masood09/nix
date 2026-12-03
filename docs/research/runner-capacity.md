# Can free GitHub runners build every host?

Research for [#210](https://github.com/masood09/nix/issues/210), part of the map in [#209](https://github.com/masood09/nix/issues/209). Measured on 2026-12-03 at `289975be`.

## Answer

**Very likely yes, with one job per host.** All 11 hosts fit on the disk that public-repository runners have today, and upstream caches already hold most of what each host needs. No host was actually built on a runner.

- **Disk is the main limit.** GitHub guarantees only 14 GB free. `heartbeat`, `usul`, `sonic` and `ixian` need more than that. They fit because public runners currently have about 94 GB free or more, which GitHub does not promise to keep.
- **`heartbeat` is the riskiest host.** It needs at least 44 GB, and 13.6 GB of that is AI model files. It also has the most packages to compile, and none of those were timed.
- **The other seven hosts are small**: 3 to 6 GB each, with one to five packages to compile.

## Runner limits

| Limit | x86_64 | aarch64 | Source |
|---|---|---|---|
| CPU and memory | 4 cores, 16 GB | 4 cores, 16 GB | [runner reference][runners] |
| Guaranteed free disk | 14 GB | 14 GB | [runner reference][runners] |
| Free disk seen on 2026-12-03 | 94 GB (24.04), 97 GB (26.04) | 113 GB (26.04) | public job logs: [24.04][log2404], [26.04][log2604], [26.04 arm][logarm] |
| Job time | 6 hours | 6 hours | [limits][limits] |
| Jobs at once, Free plan | 20, shared by both | 20, shared by both | [limits][limits] |
| Cost, public repository | free | free | [billing][billing] |

A GitHub maintainer says public x86_64 runners have a 150 GB disk with about 90 GB free, that there are no plans to reduce it soon, and that [only 14 GB is committed][disk].

Eleven jobs fit under the 20-job limit, but two overlapping runs would queue. `ubuntu-latest` is moving to 26.04, so name the image explicitly: `ubuntu-24.04` and `ubuntu-24.04-arm`, for example.

### Freeing disk

Not needed at today's sizes. If it becomes necessary, deleting unused preinstalled tools helps. [nothing-but-nix][nbn] does this and reports 105 to 129 GiB for `/nix` on x86_64, depending on how much it removes. Those are its authors' figures. It must run before Nix is installed.

## Per host

This is what a runner with an empty Nix store would need, using only the substituters in `modules/nixos/default.nix`.

| Host | Arch | Closure (estimate) | Store space needed | Compressed download | Packages to build | Config-type builds |
|---|---|---|---|---|---|---|
| `heartbeat` | x86_64 | 42 GB | 44 GB or more | 8.9 GB + 13.9 GB | 53 | 1031 |
| `usul` | x86_64 | 31 GB | 37 GB | 9.7 GB + 0.4 GB | 12 | 999 |
| `sonic` | x86_64 | 19 GB | 24 GB | 8.1 GB + 0.1 GB | 10 | 896 |
| `ixian` | x86_64 | 12 GB | 19 GB | 6.3 GB + 0.4 GB | 28 | 671 |
| `mentat` | x86_64 | 4.6 GB | 5.2 GB | 2.3 GB | 5 | 508 |
| `guild` | x86_64 | 3.6 GB | 3.8 GB | 1.9 GB | 2 | 448 |
| `caretaker` | x86_64 | 2.8 GB | 3.3 GB | 1.7 GB | 1 | 429 |
| `accesscontrolsystem` | aarch64 | 4.3 GB | 5.6 GB | 1.6 GB | 2 | 516 |
| `meshcontrol` | aarch64 | 3.2 GB | 4.4 GB | 1.2 GB | 5 | 495 |
| `watchfulsystem` | aarch64 | 3.4 GB | 3.8 GB | 1.3 GB | 1 | 492 |
| `commrelay` | aarch64 | 2.7 GB | 3.1 GB | 1.0 GB | 1 | 471 |

- The second download figure is files fetched from their original sites because no cache has them.
- "Packages to build" counts repackaging of prebuilt software as well as real compiles, so it overstates the compile work.
- "Config-type builds" are units, config files, wrappers and similar small steps.
- Store space leaves out temporary build directories and the outputs of packages this machine has not built, so it is a lower bound.

## Packages to watch

- **`heartbeat`**: five GGUF model files (13.6 GB), the NVIDIA driver and kernel modules, the Open WebUI frontend, `mail-archiver` and `cgm-remote-monitor`. It also downloads many Minecraft mods and NuGet packages one by one, and any failed download fails the build.
- **`ixian`**: the Jovian packages, including `gamescope`, `scx-scheds`, `inputplumber` and `steamos-manager`, plus `dwarfs`.
- **aarch64**: the Authentik Go server on `accesscontrolsystem`, and Headplane with its agent on `meshcontrol`.

## Build time

Only some of `ixian`'s packages were timed, on a 12-thread laptop limited to 4 cores:

| Package | Time |
|---|---|
| `dwarfs` | 4 min 19 s |
| `mangohud` | 1 min 58 s |
| `model-router` | 41 s |
| `vpower` | 14 s |
| `inputplumber` | stopped unfinished after about 7 minutes |

Timing was stopped early, so nothing on `heartbeat` or any aarch64 host was timed. Finishing within 6 hours is an estimate for every host. Once guild's cache holds these packages, they are rebuilt only when their inputs change.

## Method

1. Evaluated each host's toplevel and exported its full derivation graph with `nix derivation show -r`.
2. Walked the graph from the toplevel as an empty store would. Each path was looked up in the configured substituters and accepted only if it named a trusted signing key. Anything not found counted as a build, and its inputs were looked up in turn.
3. Took sizes from the caches' metadata, and the sizes of uncached downloads from HTTP headers where the server gave one.

Closure sizes are estimates, because the references of unbuilt outputs are inferred from their derivations. As a check, the estimate for `usul` was 30.7 GB and the running `usul` system, a slightly different build, is 29.9 GB.

Evaluating `heartbeat` requires import-from-derivation (Stylix's colour schemes), so CI cannot turn that off.

## Not verified

- A full build of any host on a GitHub runner.
- Memory use of the large builds against the runner's 16 GB.
- Compile times on aarch64 runners.

## Question this raises

Should CI build and cache `heartbeat`'s 13.6 GB of model files? They are fixed downloads, and they would take space on guild and upload time from the runner.

[runners]: https://docs.github.com/en/actions/reference/runners/github-hosted-runners
[limits]: https://docs.github.com/en/actions/reference/limits
[billing]: https://docs.github.com/en/actions/concepts/billing-and-usage
[disk]: https://github.com/actions/runner-images/issues/14492#issuecomment-5191479879
[nbn]: https://github.com/wimpysworld/nothing-but-nix
[log2404]: https://github.com/wimpysworld/nothing-but-nix/actions/runs/47189768306/job/144551698210
[log2604]: https://github.com/wimpysworld/nothing-but-nix/actions/runs/47189768306/job/144551698046
[logarm]: https://github.com/wimpysworld/nothing-but-nix/actions/runs/47189768306/job/144551698215
