# Cache servers for guild

Research for [#211](https://github.com/masood09/nix/issues/211), part of the CI and binary cache map [#209](https://github.com/masood09/nix/issues/209). Checked on 2026-12-03.

**Question.** Which Nix binary cache servers suit guild, when uploads come from short-lived GitHub-hosted runners and the fleet reads over the tailnet?

## Answer

Two finalists, both storing on guild's own `cipool`:

- **Attic**: the smaller setup. One server and a database, local disk storage, a NixOS module in nixpkgs, chunk deduplication, and it skips paths that upstream caches already signed. Its weak points are slow development and upload tokens that cannot be revoked one at a time.
- **niks3**: the stronger upload security and retention. Runners log in with GitHub's own short-lived identity token, limited to a branch if wanted, so no upload secret exists. Retention works on whole closures, with pins. It costs three services instead of two (niks3, PostgreSQL and an S3 store), has no module in nixpkgs, and uploads whole closures, including what `cache.nixos.org` already has.

Recommendation: **Attic if fewer moving parts matter most, niks3 if having no long-lived upload secret matters most.** I lean towards Attic for a fleet of 11 hosts. The answer to [#212](https://github.com/masood09/nix/issues/212) could change that: if runners end up needing a stored secret to join the tailnet anyway, niks3's main advantage shrinks.

**xilo** is the one to watch. On paper it beats Attic on most points, but it is five months old, has one main author, and had a serious bug fixed the day before this was written.

## Comparison

"Pinned" means `nixpkgs` at `0dc498bf` (nixos-26.05, which builds guild). "Unstable" means `nixpkgs-unstable` at `2786a2a7`.

| | Attic | niks3 | xilo | Harmonia | ncps | S3 bucket + `nix copy` |
|---|---|---|---|---|---|---|
| Upload from a runner | own client, HTTPS | own client or GitHub Action, HTTPS | own client or GitHub Action, HTTPS | none; `nix copy` over SSH into the host's store | `nix copy` over HTTP `PUT` | `nix copy` to S3 |
| Upload credential | signed token with expiry and per-cache rights; cannot be revoked singly | GitHub identity token, or one static token | per-cache token, revocable | SSH key | none by default; can require a trusted signature | S3 key |
| Signing key | server | server, or an external signer | server | server | server | every uploading runner |
| Skips upstream paths | yes, by signing key name | **no** | yes, by signing key name | not needed; the server can fetch them itself | no, the upload path skips the check | no |
| Deduplication | chunks, across caches | identical NARs only | chunks, across caches | files, through Nix's store optimiser | optional chunks | identical NARs only |
| Retention | per path, by last download | per closure, by last push, plus pins | per path, by last download, plus size and free-space limits | Nix garbage collector and roots | size limit, least recently used | none that understands closures |
| Storage on ZFS | local directory | needs an S3 server | local directory | a Nix store | local directory | needs an S3 server |
| Other services | PostgreSQL advised | PostgreSQL and S3 | none | SSH access for runners | none | S3 |
| Module in pinned nixpkgs | yes | **no** (own flake) | no (own flake) | yes | yes | yes (Garage) |
| Package, pinned / unstable | 2025-09-24 / 2026-07-06 | 1.6.0 / 1.18.0 | none | 3.1.0 / 3.3.0 | 0.9.4 / 0.10.1 | n/a |
| Project health | slow; no releases | very active | very active, very new | very active | active, calls itself early stage | n/a |

All of them store x86_64 and aarch64 paths side by side, because a cache never runs what it holds. The clients that runners need are also available for both: Attic's package covers all Linux platforms, and niks3 and xilo publish x86_64 and arm64 builds.

## Finalist: Attic

- **Uploads.** The client drops every path signed by a configured upstream key name before it uploads ([`push.rs`][attic-push]). The key list is per cache, so all of the fleet's upstream caches can be listed.
- **Upload tokens.** Tokens are signed, carry an expiry and name the caches they can push to ([`make_token.rs`][attic-token]). Revoking one is still an open request from 2023 ([#34][attic-34]). The only way to cancel a leaked token is to change the signing secret, which cancels all of them.
- **Signing.** The server signs when a path is fetched, so runners never hold the key ([README][attic-readme]). The private key lives in the database.
- **Retention.** A path is deleted once both its upload and its last download are older than the limit ([`gc.rs`][attic-gc]). It does not follow references, and there is no pinning ([#83][attic-83]). A dependency can expire while the host that uses it is still current. The next push uploads it again if the runner has it.
- **Storage.** It writes to a local directory or S3. The project recommends PostgreSQL for production ([config template][attic-config]).
- **ZFS.** Users reported very slow SQLite on ZFS ([#113][attic-113], still open). The related OpenZFS bug was closed in August 2025 ([openzfs#14290][zfs-14290]), but one user saw the same slowness on ext4. PostgreSQL avoids the question, and this repo already has a module for it.
- **Health.** The last commit on `main` is from 2026-07-06, after a burst of work in June. Between December 2025 and then there was a single commit. There are no releases or tags, and the README still says "early prototype". An active fork, [Celler][celler], was started because its authors thought development had stalled. It is at 1.0.0-rc.1 and is not in nixpkgs, but it documents a way to migrate from Attic.

The pinned package is from September 2025. The repo's usual answer is to take such packages from `nixpkgs-unstable`, which has the July 2026 version. One user of that version had to add a user name to the PostgreSQL connection string ([#352][attic-352]).

## Finalist: niks3

- **Uploads.** The server hands the client signed upload links, and the client sends data straight to S3 ([README][niks3-readme]). A runner therefore has to reach two endpoints: niks3 and the S3 server.
- **Upload login.** niks3 accepts GitHub's identity tokens and can require a repository and a branch, for example `refs/heads/main` ([OIDC][niks3-oidc]). Pull requests from forks can still download, but not upload ([GitHub Actions][niks3-gha]).
- **Signing.** The key stays on the server, or with an external signer.
- **Whole closures.** The client lists the full closure and uploads whatever the cache lacks, with no upstream filter ([`upload.go`][niks3-upload], [`nixstore.go`][niks3-nixstore]). The first push of each host is therefore its full size. In return, hosts can be rebuilt from guild when an upstream cache is down or has deleted a path.
- **Retention.** Closures expire by age since they were last pushed or checked by a push, 30 days by default. Dependencies stay for as long as a closure needs them. Pins keep a named closure, such as each host's current system, for as long as the pin exists ([Pinning][niks3-pin]).
- **Health.** More than 1,000 commits in the past year, with 1.19.0 released on 2026-11-20. It serves `cache.numtide.com`, which this fleet already uses. Releases 1.14 and 1.18 fixed cases where garbage collection deleted data that a running push needed ([releases][niks3-releases]), so the pinned 1.6.0 is too old. Use the unstable package or the project's flake.
- **Garage.** Not on niks3's list of tested S3 providers ([list][niks3-s3]), but people run it: 1.16.1 and 1.16.2 fixed Garage-specific problems.

### Where the S3 store should live

A Garage instance on guild's `cipool`, not the one on heartbeat. Using heartbeat would:

- make every download and upload depend on two hosts;
- send NAR traffic across the network twice, if niks3 serves reads from a private bucket;
- require runners to reach heartbeat, which runs the fleet's primary services;
- leave `cipool`, bought for this purpose, unused.

The repo's Garage module (`modules/services/garage`) already supports its own ZFS datasets, so a second instance is mostly configuration. It would still be another service to run and secure. The same reasoning applies to Attic, which should use its local storage.

## Worth watching: xilo

[xilo][xilo] is a single Go program with local storage, chunk deduplication, upstream filtering, revocable tokens, size limits and a minimum-free-space setting. It also needs no database server. Reasons to wait:

- The repository was created on 2026-07-09, has about 30 stars and is almost entirely one person's work.
- A bug that let the server keep records of data it had lost, and then send cut-off downloads, was fixed on 2026-12-02 ([#64][xilo-64]). The latest release, 2.0.2 from 2026-11-18, does not have the fix.
- It is not in nixpkgs and uploads only with static tokens.

Its benchmarks are the only side-by-side numbers I found. They show Attic downloading at 125 MB/s on two cores ([benchmarks][xilo-bench]), which is about the speed of gigabit Ethernet. They were measured by a competitor, so treat them as a rough guide.

## Ruled out

- **Harmonia.** A very good server, but it only serves a Nix store and has no upload route ([`main.rs`][harmonia-main]). Runners would need SSH access to write into that store. Nix accepts unsigned paths only from trusted users, and its manual equates that with root access. Signing on the runner avoids that, but puts a signing key in GitHub. guild's main store is also on the small system disk, so a second store on `cipool` would be needed, plus scripts to manage garbage collection roots.
- **nix-serve-ng.** Serves a Nix store like Harmonia, with the same upload problem. The last commit was 2026-04-30.
- **ncps.** Built to cache upstream downloads, which is a different job. Uploads have no login of their own: they are open to anyone who can reach the server unless it requires signatures, which puts a signing key on each runner ([reference][ncps-ref]). The README warns that data consistency is not guaranteed. Upgrading from 0.9 to 0.10 on SQLite deletes existing signatures ([#1562][ncps-1562], open), and those are exactly the pinned and unstable versions.
- **Plain S3 or file store.** Runners would hold both the signing key and write access to the whole bucket. Nothing removes old closures safely, because age-based deletion does not know what a newer closure still uses.
- **Celler.** See Attic. Reconsider it once it has a stable release and a nixpkgs module.
- **Cachix.** Hosted on the internet, while this cache has to stay on the tailnet.
- **[hestia][hestia] and Magic Nix Cache.** They store builds in GitHub's own Actions cache, which fleet hosts cannot read. They could still speed up runs that may not write to guild, such as pull requests from forks.
- **Small or new projects** (`mifka01/cache-server`, `jeiang/garret`): very few users and not in nixpkgs.

## Not verified

- Nothing was installed or measured. Speed, disk use and ZFS behaviour on guild are unknown.
- How much disk each finalist needs. That depends on the closure sizes from [#210](https://github.com/masood09/nix/issues/210), and matters most for niks3.
- Whether the niks3 flake's module evaluates on nixos-26.05. Its own flake uses unstable.
- The nixpkgs findings come from reading the sources at the locked revisions, not from evaluating guild.

## Questions for the map

- Should guild hold complete closures, or only what upstream caches lack? Complete closures let a host be rebuilt when upstream is down, and cost more disk and upload time. Attic can do either, niks3 only the first.
- Should each host's current system be protected from deletion? Only niks3 does this directly.

## Sources

Project sources were read at these commits: Attic `7a19204d`, niks3 `726e3623`, xilo `aad87638`, Harmonia `cd299cfe`, ncps `89395b34`, nix-serve-ng `2c30a4d5`, Celler `590c6bca`. Dates, commit counts and releases come from the GitHub API.

- nixpkgs: [pinned module list][np-stable], [unstable module list][np-unstable], and `pkgs/by-name` at the same revisions.
- Nix: [`nix copy`](https://nix.dev/manual/nix/latest/command-ref/new-cli/nix3-copy), [S3 store](https://nix.dev/manual/nix/latest/store/types/s3-binary-cache-store), [`trusted-users`](https://nix.dev/manual/nix/latest/command-ref/conf-file.html#conf-trusted-users).
- This repo: `machines/guild/`, `modules/services/garage/`, `modules/nixos/default.nix`.

[attic-readme]: https://github.com/zhaofengli/attic/blob/7a19204df10d606c5070e6bb72615c3461900c05/README.md
[attic-push]: https://github.com/zhaofengli/attic/blob/7a19204df10d606c5070e6bb72615c3461900c05/client/src/push.rs
[attic-token]: https://github.com/zhaofengli/attic/blob/7a19204df10d606c5070e6bb72615c3461900c05/server/src/adm/command/make_token.rs
[attic-gc]: https://github.com/zhaofengli/attic/blob/7a19204df10d606c5070e6bb72615c3461900c05/server/src/gc.rs
[attic-config]: https://github.com/zhaofengli/attic/blob/7a19204df10d606c5070e6bb72615c3461900c05/server/src/config-template.toml
[attic-34]: https://github.com/zhaofengli/attic/issues/34
[attic-83]: https://github.com/zhaofengli/attic/issues/83
[attic-113]: https://github.com/zhaofengli/attic/issues/113
[attic-352]: https://github.com/zhaofengli/attic/issues/352
[zfs-14290]: https://github.com/openzfs/zfs/issues/14290
[celler]: https://github.com/celler-cache/celler
[niks3-readme]: https://github.com/Mic92/niks3/blob/726e36234cbbf11822424c60c26627bf0a3fd2c2/README.md
[niks3-upload]: https://github.com/Mic92/niks3/blob/726e36234cbbf11822424c60c26627bf0a3fd2c2/client/upload.go
[niks3-nixstore]: https://github.com/Mic92/niks3/blob/726e36234cbbf11822424c60c26627bf0a3fd2c2/client/nixstore.go
[niks3-oidc]: https://github.com/Mic92/niks3/wiki/OIDC
[niks3-gha]: https://github.com/Mic92/niks3/wiki/GitHub-Actions
[niks3-pin]: https://github.com/Mic92/niks3/wiki/Pinning
[niks3-s3]: https://github.com/Mic92/niks3/wiki/S3-Provider-Comparison
[niks3-releases]: https://github.com/Mic92/niks3/releases
[xilo]: https://github.com/stubbedev/xilo
[xilo-64]: https://github.com/stubbedev/xilo/issues/64
[xilo-bench]: https://github.com/stubbedev/xilo/blob/aad8763830b79a8333f71a126a2cd41628826725/docs/benchmarks.md
[harmonia-main]: https://github.com/nix-community/harmonia/blob/cd299cfe0a309a524b2c52935bb5d6f7133409f5/harmonia-cache/src/main.rs
[ncps-ref]: https://github.com/kalbasit/ncps/blob/89395b34c03c4c9492e24fd38e6ae6580d7ef6b2/docs/docs/User%20Guide/Configuration/Reference.md
[ncps-1562]: https://github.com/kalbasit/ncps/issues/1562
[hestia]: https://github.com/Mic92/hestia
[np-stable]: https://github.com/NixOS/nixpkgs/blob/0dc498bfe49baeb18b0f9891e800b53bb2603193/nixos/modules/module-list.nix
[np-unstable]: https://github.com/NixOS/nixpkgs/blob/2786a2a72088ecf32aea5b3ec52099e6a7cff78f/nixos/modules/module-list.nix
