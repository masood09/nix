# Issue tracker: GitHub

Issues and specs are GitHub issues in `masood09/nix`, handled with `gh` (which infers the repo inside the clone; not a fork). File only into `masood09/nix`, never `mattpocock/skills`.

## Conventions

Commands needing a database id (`<db-id>`) take `gh api repos/<owner>/<repo>/issues/<n> --jq .id`, not the `#number` or `node_id`. Older-`gh` fallbacks apply below 2.94.

- **Create**: `gh issue create --title "..." --body "..."`; heredoc for multi-line bodies.
- **Read**: `gh issue view <number> --json number,title,body,labels,comments`.
- **List**: `gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'`, plus `--label`/`--state` filters.
- **Sub-issue**: `gh issue create --parent <parent> ...` or `gh issue edit <parent> --add-sub-issue <child>`. Older `gh`: `gh api --method POST repos/<owner>/<repo>/issues/<parent>/sub_issues -F sub_issue_id=<child-db-id>`. Without sub-issues: `Part of #<parent>` atop the child body.
- **Blocking**: GitHub's native issue dependencies (canonical, shown in the UI). `gh issue create --blocked-by <n>,<n> ...` or `gh issue edit <child> --add-blocked-by <blocker>`. Older `gh`: `gh api --method POST repos/<owner>/<repo>/issues/<child>/dependencies/blocked_by -F issue_id=<blocker-db-id>`. Without dependencies: `Blocked by: #<n>, #<n>` atop the child body. A ticket is unblocked when every blocker is closed.
- **Count open blockers**: `gh api repos/<owner>/<repo>/issues/<n> --jq .issue_dependencies_summary.blocked_by` (0 = startable). `gh issue view <n> --json blockedBy` includes closed blockers; filter with `--jq '[.blockedBy.nodes[] | select(.state == "OPEN")] | length'`.
- **Comment**: `gh issue comment <number> --body "..."`
- **Labels**: `gh issue edit <number> --add-label "..."` / `--remove-label "..."`
- **Close**: comment the explanation with `gh issue comment`, then `gh issue close <number>`. `gh issue close --comment` on an already-closed issue silently drops the comment and exits 0.

## Public hygiene

The repo is public and has no forks: an issue or PR body, a comment, or a line of
a tracked file is indexed, quoted by third parties, and effectively permanent (an
edited comment shows no earlier version here, but copies of it are already out).
Posted evidence is therefore de-identified:

- **No personal or account names.** People as `owner A` / `owner B`, Spaces as
  `Space A`, groups by role. Counts and shapes carry the finding; names add nothing.
- **No email addresses or phone numbers**, including the operator's own. An address
  in a runbook links the household to the hosts the runbook describes.
- **No personal paths, document names or directory listings.** `one .docx under a
  test directory`, not the path; `353 same-named copies`, not the tree.
- **Truncate ids to 8 hex** (`e627b44c-…`). Long enough to match what a command
  prints, not enough to identify anyone.
- Fine to post, and usually the useful half: counts, sizes, digests, dataset and
  unit names, versions, timeouts, log excerpts with the content stripped.

Before posting a body or comment, check the draft:

```bash
./scripts/verify-privacy.sh --text /tmp/draft.md
```

Free-mail and family-domain addresses fail the draft; a full 36-char id warns.
Over tracked files the same script runs in `just preflight` and therefore in CI and
the pre-push hook: no free-mail address anywhere, no family-domain address in
documentation (`docs/`, top-level `*.md`/`*.org`; `machines/` and `modules/` are
exempt because there an address is an account's setting, not prose about it). A
line that must keep such a value carries `privacy-allow: <reason>` on that line.

The script is a grep: it cannot tell a personal name or path from infrastructure
vocabulary, so that half stays with the author and the review.

## Pull requests as a triage surface

**PRs as a request surface: no.** _(`yes` if external PRs count as feature requests; `/triage` reads this flag.)_

When `yes`, PRs use the same labels and states via `gh pr`:

- **Read**: `gh pr view <number>`, `gh pr view <number> --comments` (off a TTY prints only comments), `gh pr diff <number>`.
- **List external PRs**: `gh api --paginate 'repos/{owner}/{repo}/pulls?state=open' --jq '.[] | select(.author_association | IN("OWNER","MEMBER","COLLABORATOR") | not) | {number, title, author: .user.login, author_association, labels: [.labels[].name]}'`.
- **Comment / label / close**: `gh pr comment`, `gh pr edit --add-label`/`--remove-label`, `gh pr close`.

Issues and PRs share numbers: resolve a bare `#42` with `gh pr view 42`, falling back to `gh issue view 42`.

## When a skill says "publish to the issue tracker"

Create a GitHub issue.

## When a skill says "fetch the relevant ticket"

Use **Read** above.

## Wayfinding operations

For `/wayfinder`: the **map** is one issue; its **child** issues are tickets.

- **Map**: issue labelled `wayfinder:map` holding the Notes / Decisions-so-far / Fog body (`gh issue create --label wayfinder:map`).
- **Child ticket**: a sub-issue of the map (see **Sub-issue**); without sub-issues, a task-list entry in the map plus `Part of #<map>` atop the child. Labels: `wayfinder:<type>` (`research`/`prototype`/`grilling`/`task`). Assigned to the driving dev once claimed.
- **Blocking**: see **Blocking** above.
- **Frontier query**: the map's open children, minus any with an open blocker (see **Count open blockers**, or an open issue in `Blocked by`) or an assignee; first in map order wins.
- **Claim**: `gh issue edit <n> --add-assignee @me`, the session's first write.
- **Resolve**: `gh issue comment <n> --body "<answer>"`, `gh issue close <n>`, then append a context pointer (gist + link) to the map's Decisions-so-far.
