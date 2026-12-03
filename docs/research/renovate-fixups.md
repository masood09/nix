# Renovate fix-ups that still run CI

Research for [#213](https://github.com/masood09/nix/issues/213), checked 2026-12-03. Nothing here has been built or tried in this repo.

## Recommendation

1. **Run the fix-ups on `pull_request` instead of `pull_request_target`.** Renovate's branches are in this repo, not a fork, so the ordinary event can already push to them. No Actions policy is needed.
2. **Split each fix-up into two jobs.** One job generates the files with a read-only token. A second job runs no upstream code and only commits those files. Today, code from a new mail-archiver release runs in the same job as a token that can push to `main`.
3. **Push with the built-in `GITHUB_TOKEN` and click "Approve workflows to run" on the pull request.** This stores no key. There were 8 such pull requests between 27 October and 3 December.
4. **Let Renovate do the weekly `flake.lock` bump.** Its pull requests run CI without a click.

If the clicks become a nuisance, use a GitHub App token in the commit job instead. Nothing else in the design changes.

## What GitHub does today

### `pull_request_target` is blocked

- Since 2 December 2026, GitHub blocks this event in public repos that have no Actions event policy of their own ([docs][prt], [changelog][prt-log]). This repo has none, and its runs began failing that day.
- The setting is in the repo, under **Settings > Actions > Policies** ([docs][policy-how]). Policies exist for repos, organizations and enterprises, so a personal account sets them per repo ([docs][policies]).
- A policy lists the allowed events, the allowed actors, or both. It can be limited to named workflow files ([API][policy-api]). Allowing `pull_request_target` for the three fix-up files would bring them back.
- A policy's event list is an allowlist. Without a file limit, it applies to every workflow and blocks any event left off the list.

### `GITHUB_TOKEN` pull requests wait for approval

The ticket's premise is out of date. [Since June 2026][bot-log], there are three cases ([docs][token]):

| Action with `GITHUB_TOKEN` | Workflow runs |
| --- | --- |
| Open a pull request, or push to an open one | `pull_request` runs are created, but wait for someone with write access to approve them |
| Push to a branch | No `push` runs |
| Send `workflow_dispatch` or `repository_dispatch` | Runs start at once |

- Current `flake.lock` pull requests opened by `github-actions[bot]` in other repos show this: their runs are marked `action_required` ([example][ex-approval]).
- Runs left unapproved for 30 days fail ([docs][approve]).
- Pull requests from a GitHub App token or a personal access token run without approval ([docs][token]). Renovate is a GitHub App, and [its pull requests run CI directly][ex-renovate-ci].

### What counts as a required check

- The check must pass on the newest commit, so a fix-up commit needs its own CI run ([docs][checks]).
- Checks from a `workflow_dispatch` run do not count ([docs][checks]). Starting CI by hand after a push is therefore not a way round the approval.

### Same-repo pull requests can write

`pull_request` limits the token to read-only and withholds secrets only for forks and Dependabot ([docs][events]). Renovate's pull requests here are neither. One difference from `pull_request_target` is that the event does not run while the pull request has a merge conflict ([docs][events]).

## What Renovate can do

This repo uses the Mend-hosted app: its pull requests come from `renovate[bot]` and link to the Mend job log.

- **Post-upgrade commands**: not available. Free users "cannot modify nor request arbitrary commands" ([FAQ][mend-faq]). Trusted open source projects on the OSS plan can ask Mend to allow a command. Paying customers can allow their own.
- **`flake.lock` refresh**: available. The nix manager runs `nix flake update` ([docs][ren-nix], [source][ren-nix-src]) but is off by default. The hosted app does this in other repos ([example][ex-renovate-lock]).
- **Re-locking headplane after a tag bump**: not available. A regex-manager update does not run the nix manager's lock step ([source][ren-updated]).
- **Fix-up commits stop Renovate updating a branch.** It treats the branch as edited unless the author is listed in `gitIgnoredAuthors` ([docs][ren-authors]). `renovate.json` does not set this today.

## The upstream-code risk

`update-mailarchiver-deps.sh` runs nixpkgs' `fetch-deps`. That runs the package's restore step in a plain `nix-shell`, not in the Nix build sandbox ([source][fetch-deps]). The restore evaluates mail-archiver's project files, which can run code.

The job also holds a `contents: write` token, which `actions/checkout` leaves on disk by default ([docs][checkout]). A compromised mail-archiver release could use it to push to `main`, which the fleet's weekly auto-upgrade follows. This happens before anyone reviews the pull request, and changing the trigger does not fix it. Splitting the jobs does.

The other two scripts only download files and update the lock.

## Options compared

| Option | CI on the fix-up commit | Security cost |
| --- | --- | --- |
| Allow `pull_request_target` by policy | After approval | Highest. Restores an event that gives fork pull requests a privileged token. Only each workflow's `if:` line keeps forks out. |
| **`pull_request`, split jobs, `GITHUB_TOKEN`** | After approval | Lowest. No stored key, and forks cannot write. |
| `pull_request`, split jobs, GitHub App token | Automatic | A long-lived private key in repo secrets. Any workflow on a same-repo branch can read it, so Renovate could too. Renovate can already push to `main`, so this adds little. |
| `workflow_run` on `main`, GitHub App token | Automatic | The key can be limited to workflows on `main`. The privileged job must check which repo and branch the files came from, because a fork can supply them. |
| Personal access token | Automatic | A long-lived token tied to the user's own account. The App token is narrower and expires after an hour. |
| Renovate post-upgrade commands | Automatic | Not available on the free hosted plan. |
| Self-hosted Renovate in Actions | Automatic | Fix-up commands run beside a token that can write to the repo, plus a Renovate setup to maintain. |
| Fix-ups by hand | Automatic | None, but every such pull request fails CI until someone pushes the fix. |

"After approval" means one click per pushed fix-up.

### Approval rules

The "Approval for running fork pull request workflows" setting covers forks only ([docs][repo-settings]). It does not remove the click for `GITHUB_TOKEN` pull requests.

## Stopgap

Moving the three workflows to `pull_request` is the safer stopgap. It needs no policy and gives forks nothing.

Re-allowing `pull_request_target` for just those three files would restore the previous level of risk. The current `if:` lines do keep forks out. Either way, leave the mail-archiver workflow off until its jobs are split.

## Details for the build

- Keep the existing `if:` conditions, and set `persist-credentials: false` in the generating job.
- The commit job should copy only the expected files. Those files are still shaped by upstream code, so read the diff before merging.
- Add the fix-up author to `gitIgnoredAuthors`. If Renovate rebuilds a branch, the fix-up then runs again.
- For the lock bump, enable Renovate's nix manager with `lockFileMaintenance`. Switch off its other updates, because it may also propose new nixpkgs release branches.

## Not verified

- Whether the hosted app can update this repo's 23 inputs within its free limits of 3 GB of memory and 30 minutes ([limits][mend-limits]). If not, keep the weekly workflow and approve its pull request.
- The approval step on a fix-up pushed to a *Renovate* pull request. The docs cover it, but the live examples are pull requests that `github-actions[bot]` opened.
- Whether the default block still covers other workflows once a policy limited to three files exists.

[prt]: https://docs.github.com/en/actions/reference/security/securely-using-pull_request_target#default-policy-for-pull_request_target
[prt-log]: https://github.blog/changelog/2026-11-02-pull_request_target-blocked-by-default-december-2/
[policy-how]: https://docs.github.com/en/actions/how-tos/administer/control-workflow-execution
[policies]: https://docs.github.com/en/actions/concepts/about-actions-policies
[policy-api]: https://docs.github.com/en/rest/actions/policies#create-a-repository-actions-policy
[bot-log]: https://github.blog/changelog/2026-06-11-bot-created-pull-requests-can-run-workflows-if-approved/
[token]: https://docs.github.com/en/actions/concepts/security/github_token#when-github_token-triggers-workflow-runs
[approve]: https://docs.github.com/en/actions/how-tos/manage-workflow-runs/approve-runs-from-forks
[checks]: https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/collaborating-on-repositories-with-code-quality-features/troubleshooting-required-status-checks
[events]: https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#pull_request
[repo-settings]: https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository
[mend-faq]: https://docs.renovatebot.com/mend-hosted/faq/
[mend-limits]: https://docs.renovatebot.com/mend-hosted/overview/#resources-and-scheduling
[ren-nix]: https://docs.renovatebot.com/modules/manager/nix/
[ren-nix-src]: https://github.com/renovatebot/renovate/blob/45.14.1/lib/modules/manager/nix/artifacts.ts
[ren-updated]: https://github.com/renovatebot/renovate/blob/45.14.1/lib/workers/repository/update/branch/get-updated.ts
[ren-authors]: https://docs.renovatebot.com/configuration-options/#gitignoredauthors
[fetch-deps]: https://github.com/NixOS/nixpkgs/blob/0dc498bfe49baeb18b0f9891e800b53bb2603193/pkgs/build-support/dotnet/add-nuget-deps/default.nix
[checkout]: https://github.com/actions/checkout/blob/v7/README.md
[ex-approval]: https://github.com/samiser/nix-configs/actions?query=event%3Apull_request+actor%3Agithub-actions%5Bbot%5D
[ex-renovate-ci]: https://github.com/joshtgl/cidrwall/pull/18/checks
[ex-renovate-lock]: https://github.com/joshtgl/cidrwall/pull/18/files
