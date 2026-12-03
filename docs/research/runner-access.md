# How a GitHub runner can reach guild

Research for [#212](https://github.com/masood09/nix/issues/212), part of the CI and binary cache map [#209](https://github.com/masood09/nix/issues/209). Checked on 2026-12-03.

**Question.** How can a GitHub-hosted runner read from and upload to guild's cache, and what does each way expose to a malicious pull request?

## Answer

- **Headscale supports a locked-down, short-lived runner.** The pinned version (0.29.7) can issue a key that creates a temporary node with a fixed tag, and the access policy can limit that tag to one port on guild. A local test confirmed this.
- **Three limits remain.** The runner receives the tailnet's whole private DNS list, whatever the policy says. A reusable key has to be stored in GitHub, because Headscale cannot yet accept GitHub's own identity tokens. A node that has joined stays joined until it disconnects or is deleted, even after its key expires.
- **Recommendation: join the tailnet, and upload only from `main`.** Keep the join key and the upload credential in a GitHub environment that only `main` can use.
- **Pull requests should start without access to guild.** They build from the public upstream caches. If [#210](https://github.com/masood09/nix/issues/210) shows that is too slow, pull requests from branches in this repo could get a separate read-only key. Pull requests from forks cannot get one.

The choice is made in [#215](https://github.com/masood09/nix/issues/215).

## Reading and uploading carry different risks

Every host that trusts the cache runs what it serves, so **an upload credential is as sensitive as permission to deploy**. A read credential reveals the cache's contents and gives a foothold limited to one port.

A network rule cannot tell a read from an upload on the same port. The cache server must require its own credential for uploads, even from inside the tailnet. The signing key should stay on guild if the chosen server allows it ([#211](https://github.com/masood09/nix/issues/211)).

## What GitHub gives each kind of run

| Run | Workflow file comes from | Repository secrets | GitHub identity (OIDC) token | Environment limited to `main` |
|---|---|---|---|---|
| Pull request from a fork | the pull request | no | no | no |
| Pull request from a branch in this repo | the pull request | **yes** | **yes**, if the workflow asks | no |
| Renovate pull request | the pull request | **yes** | **yes**, if the workflow asks | no |
| Dependabot pull request | the pull request | only Dependabot secrets | no, by default | no |
| Push to `main` | `main` | yes | yes | yes |

- A `pull_request` run uses the workflow file from the pull request's merge commit ([GitHub][prt]). An `if:` condition in that file therefore protects nothing on a branch in this repo.
- Forks get no secrets and a read-only token ([GitHub][events]). An identity token needs `id-token: write`, and a fork's permissions typically can't be raised to write ([GitHub][syntax]).
- Dependabot runs are treated like forks ([GitHub][dependabot]). GitHub documents no such rule for Renovate, whose branches live in this repo, so its pull requests get the same access as the owner's. This row is inferred from those rules, not tested.
- Renovate's own pull requests contain version bumps, but a bumped GitHub Action runs in that pull request with whatever the job can read.

### Environments are the boundary

Environment secrets reach only jobs that name the environment, and the branch rule is matched against the run's ref ([GitHub][envs]). A pull request's ref is not `main`, so a changed workflow file does not get past it. Three details matter:

- **Choose "Selected branches and tags" and list `main`.** "Protected branches only" allows every branch while no branch protection exists, and the map switches branch protection on last.
- **The boundary is only as strong as write access to `main`.** A workflow on a branch in this repo can ask for a write token. Direct pushes to `main` should be allowed for the owner only, which [rulesets][rulesets] support through a bypass list.
- **Keep `pull_request_target` away from these secrets.** It runs in the context of the default branch ([GitHub][events]), so it can pass a `main`-only rule. GitHub's new default block on it helps here.

## Joining the tailnet

### What Headscale 0.29.7 supports

`flake.lock` pins a nixpkgs revision whose `headscale` package is [0.29.7][nixpkgs-hs]. Nothing in the flake overrides it.

I ran that version locally with three Tailscale 1.104.5 clients and a policy that allowed `tag:ci-runner` to reach one port on `tag:cache`.

| Need | Supported | Evidence |
|---|---|---|
| Short-lived node | yes | `preauthkeys create --ephemeral`. Logging out deletes the node at once ([source][logout]), seen in the test. A runner that dies without logging out is removed after an idle timeout, 30 minutes by default in [the NixOS module][nixos-hs]. |
| Fixed tag | yes | The tag comes from the key. A client asking for a different tag is refused ([source][tags]), seen in the test. |
| Limit to one port on guild | yes | The allowed port answered and another port on the same host did not. |
| Hide other machines | yes | The runner's peer list held only the cache host. Peers come from the policy ([source][peers]). |
| Single-use or expiring key | yes | One use and one hour are the defaults ([docs][hs-reg]). A spent, expired key was refused. |
| Hide private DNS records | **no** | Every node gets the same extra records ([source][dns]). The restricted runner still received them with `--accept-dns=false`. |
| End a session when its key expires | **no** | After its key expired, the joined node stayed connected. Tagged nodes have no expiry of their own. |
| GitHub identity token instead of a stored key | **no** | Requested in [headscale#3303](https://github.com/juanfont/headscale/issues/3303), planned for 0.33. |
| API key that can only create runner keys | **no** | Any valid API key opens the whole API ([source][apikey]), so one must never be stored in GitHub. |

### Policy

The live policy is in Headscale's database and was not read. These rules only add access, so they restrict the runner only if no existing rule covers it. Rules with `*` or `autogroup:tagged` as the source would. With no policy, or one without `acls` or `grants`, Headscale allows everything ([docs][hs-policy]).

```json
{
  "tagOwners": { "tag:ci-runner": [], "tag:cache": [] },
  "grants": [
    { "src": ["tag:ci-runner"], "dst": ["tag:cache"], "ip": ["tcp:<cache port>"] }
  ]
}
```

Tagging guild changes which existing rules match it. A `hosts` alias for guild avoids that. The policy's `tests` block can assert that the runner is denied elsewhere, and a failing test rejects the policy when it is saved.

### The Tailscale GitHub Action

The [official action][ts-action] (v4.4.0) works with a Headscale key through its `authkey` input and `args: --login-server=...`. Its recommended OAuth and identity-token logins need features Headscale 0.29.7 lacks. From its [source][ts-main]:

- Add `--accept-dns=false`. This fleet's Headscale config replaces each node's DNS servers with ones inside the tailnet, which a restricted runner cannot reach, so name lookups would fail for the whole job. The job then needs guild's address from `tailscale status`.
- Add `--shields-up` to refuse incoming connections.
- The action always passes `--accept-routes`. Repeating the flag is an error in 1.104.5, so the policy must keep subnet routes away from the runner.
- Keep the action's pinned client, 1.104.4. Clients from 1.106 may fail to connect to older ones until Headscale is on [0.29.8][hs-changelog].

### Ways to issue the key

| Way | Stored in GitHub | Available | Trade-off |
|---|---|---|---|
| Reusable, temporary-node, tagged key with an expiry | the key | now | Simple. If it leaks, anyone can join as a runner until it expires. Needs rotation. |
| [headscale-sts][sts]: swaps a GitHub identity token for a single-use key | nothing | now | Its rules can require this repo and `main`. It is a new project with few users, must be reachable from the internet, and holds an all-access Headscale API key. |
| Headscale OAuth client limited to one tag | the client secret | [0.30][hs-changelog], unreleased | Still a stored secret, but it works with the official action. |
| Headscale accepting GitHub identity tokens | nothing | planned for 0.33 | The best fit once it exists. |

Any rule that trusts a GitHub identity token should check the repository, `ref` **and** `event_name`, because `pull_request_target` also runs with the default branch's ref.

## Options compared

| Option | Runner can read the cache | Runner can upload | New exposure to the internet | Main drawback |
|---|---|---|---|---|
| **Join the tailnet** | yes | yes | none | Private DNS list is visible to the runner |
| Token-protected upload endpoint | no | yes | an upload service | Its bugs are exposed to everyone |
| Restricted SSH upload | no | yes | an SSH port | Needs careful limits on the account |
| Tunnel service (Cloudflare) | only by breaking the tailnet-only rule | small files only | a hostname at the provider | 100 MB request limit on the free plan |
| guild fetches results from GitHub | no | not needed | none | Build results become public on GitHub |

What a malicious pull request could get, assuming upload credentials sit in the `main`-only environment:

| Option | Fork | Branch in this repo, Renovate included |
|---|---|---|
| Join, `main` only | nothing | nothing |
| Join, plus a read-only key for pull requests | nothing | the key: cache contents, the private DNS list and one port on guild, until the key is revoked and any joined nodes are deleted |
| Upload endpoint, SSH or tunnel | the public login surface, like anyone else | the same |
| guild fetches from GitHub | nothing, if guild accepts only `main` results | the same |

If an upload credential were stored as an ordinary repository secret instead, any branch in this repo could use it to put content into the cache that hosts trust. That holds for every option that uploads.

### Token-protected upload endpoint

[Attic][attic] tokens can be limited to pushing to named caches. [niks3][niks3] can accept GitHub identity tokens, limited to `main`, so GitHub stores no secret. Restricting the endpoint to GitHub's address ranges is not a useful defence: GitHub [advises against it][runners], because other customers share them.

The runner still could not read the cache. The same credentials also work over the tailnet, so this is better as a second lock than as a replacement.

### Restricted SSH upload

An account that may upload unsigned builds must be a trusted Nix user, which the [Nix manual][nix] calls essentially equivalent to root. Otherwise the runner must sign builds with a key guild trusts, which moves a signing key to GitHub.

### Tunnel service

Cloudflare limits request bodies to [100 MB][cf] on its free plan, and larger builds would exceed that unless the cache server splits uploads. Its [service tokens][cf-token] are stored secrets. Tailscale's equivalent, Funnel, is [not supported by Headscale][hs-features].

### guild fetches results from GitHub

A `main` run uploads its builds as GitHub artifacts, and guild downloads, checks and signs them. Nothing on GitHub can reach guild, and [attestations][attest] let guild verify which workflow and commit produced a file.

Anyone with read access to the repo can [download artifacts][artifacts], so a public repo makes the builds public. That conflicts with the tailnet-only rule unless they are encrypted first. Each run would also re-upload builds that guild already has, because the runner can't see the cache. This is the best fallback if runners must stay off the tailnet.

## Recommendation

1. Join the tailnet from `main` runs only, using a tagged, temporary-node key with an expiry.
2. Store that key and the cache's upload credential in an environment limited to `main`. If the chosen cache server accepts GitHub identity tokens, use those for uploads instead.
3. Keep the signing key on guild.
4. Start pull requests on upstream caches only. Add a read-only key for branches in this repo only if #210 shows it is needed, with its own tag so it can be revoked separately.
5. Replace the stored key with Headscale's own identity-token support when it ships.

Before this goes live, the Headscale policy needs a check for broad rules, and `main` needs a rule on who may push directly.

## Not verified

- The live Headscale policy, and whether the running server matches the pinned version.
- That a GitHub runner can reach Headscale and connect directly to guild. Otherwise traffic goes through Tailscale's relays, which may be too slow for large uploads. A test run would settle both.
- The Tailscale action itself against Headscale. The test used the same client with equivalent flags.
- Cloudflare's 100 MB limit comes from its Workers documentation. I assumed it also applies to tunnels.

[prt]: https://docs.github.com/en/actions/reference/security/securely-using-pull_request_target
[events]: https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#pull_request
[syntax]: https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#permissions
[dependabot]: https://docs.github.com/en/code-security/reference/supply-chain-security/troubleshoot-dependabot/dependabot-on-actions
[envs]: https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments
[rulesets]: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/creating-rulesets-for-a-repository#granting-bypass-permissions-for-your-branch-or-tag-ruleset
[runners]: https://docs.github.com/en/actions/reference/runners/github-hosted-runners#ip-addresses
[attest]: https://docs.github.com/en/actions/concepts/security/artifact-attestations
[artifacts]: https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts
[nixpkgs-hs]: https://github.com/NixOS/nixpkgs/blob/0dc498bfe49baeb18b0f9891e800b53bb2603193/pkgs/by-name/he/headscale/package.nix
[nixos-hs]: https://github.com/NixOS/nixpkgs/blob/0dc498bfe49baeb18b0f9891e800b53bb2603193/nixos/modules/services/networking/headscale.nix#L202
[logout]: https://github.com/juanfont/headscale/blob/v0.29.7/hscontrol/auth.go#L236
[tags]: https://github.com/juanfont/headscale/blob/v0.29.7/hscontrol/state/state.go#L2126-L2130
[peers]: https://github.com/juanfont/headscale/blob/v0.29.7/hscontrol/policy/v2/policy.go#L674
[dns]: https://github.com/juanfont/headscale/blob/v0.29.7/hscontrol/mapper/mapper.go#L133-L165
[apikey]: https://github.com/juanfont/headscale/blob/v0.29.7/hscontrol/app.go#L464-L517
[hs-reg]: https://github.com/juanfont/headscale/blob/v0.29.7/docs/ref/registration.md#pre-authenticated-key
[hs-policy]: https://github.com/juanfont/headscale/blob/v0.29.7/docs/ref/policy.md#allow-all
[hs-features]: https://github.com/juanfont/headscale/blob/v0.29.7/docs/about/features.md
[hs-changelog]: https://github.com/juanfont/headscale/blob/f0c10b2a80a683ef496f2ae90ddc9e77753a1a8c/CHANGELOG.md
[ts-action]: https://github.com/tailscale/github-action/tree/v4.4.0
[ts-main]: https://github.com/tailscale/github-action/blob/v4.4.0/src/main.ts
[sts]: https://github.com/fredrikekre/headscale-sts
[attic]: https://docs.attic.rs/reference/atticadm-cli.html
[niks3]: https://github.com/Mic92/niks3/wiki/OIDC
[nix]: https://nix.dev/manual/nix/2.31/command-ref/conf-file.html#conf-trusted-users
[cf]: https://developers.cloudflare.com/workers/platform/limits/
[cf-token]: https://developers.cloudflare.com/cloudflare-one/access-controls/service-credentials/service-tokens/
