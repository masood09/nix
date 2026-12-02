#!/bin/sh
# Hand verification for git-hooks/commit-msg: run it after changing the hook
# (`sh scripts/verify-commit-msg.sh`). Exits non-zero when a case fails.
#
# Two passes over the same hook:
#
# 1. Message files fed to the hook directly, two or three per rule, so every
#    rejection names its rule and the lookalikes a keyword rule would trip over
#    are pinned. Each case runs under bash and under dash, the shell the hook is
#    written for.
# 2. Real Git commands in a scratch repo whose core.hooksPath points at this
#    repo's git-hooks/, the way `just hooks` enables them. This is the only pass
#    that sees the messages Git writes itself as Git writes them: a merge Git
#    completes on its own, a conflicted merge, a revert and a reapply, fixup and
#    squash commits, a conflicted cherry-pick, a `commit -a -e --verbose` message
#    file, and a trailer written as a comment line.
#
# Not a flake check and not CI: it needs a Git binary and a scratch repo, and the
# repo's decision (issues #149 and #160) is to add no CI. `just preflight` lints
# Nix only, so this hook and the pre-push hook are checked by hand.

# shellcheck disable=SC1007
repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
hook=$repo/git-hooks/commit-msg
fails=0
cases=0
say() { printf '%s\n' "$*"; }

# dash is the shell the hook must run under. Found rather than assumed: it is in
# the store on NixOS hosts and not on the Mac, so `nix build` is the fallback.
dash=$(command -v dash || true)
if [ -z "$dash" ]; then
    dash=$(nix build --no-link --print-out-paths 'nixpkgs#dash' 2>/dev/null || true)
    [ -n "$dash" ] && dash=$dash/bin/dash
fi
if [ -z "$dash" ]; then
    say "no dash found: the message cases run under bash only"
fi
# Intentional word splitting: a list of shells, empty dash dropped when absent.
# shellcheck disable=SC2086
shells="bash $dash"

# ---------------------------------------------------------------------------
# Pass 1: the message rules, one good and one bad message per rule.
# ---------------------------------------------------------------------------

dir=$(mktemp -d)

check() { # name verdict expected-rule-substring message-file
    name=$1
    verdict=$2
    want=$3
    msg=$4
    # shellcheck disable=SC2086
    for sh in $shells; do
        cases=$((cases + 1))
        out=$("$sh" "$hook" "$msg" 2>&1)
        status=$?
        label=$sh
        [ "$sh" = "$dash" ] && label=dash
        if [ "$verdict" = pass ]; then
            if [ "$status" -ne 0 ]; then
                fails=$((fails + 1))
                say "FAIL [$label] $name: expected pass, got: $out"
            fi
        else
            if [ "$status" -eq 0 ]; then
                fails=$((fails + 1))
                say "FAIL [$label] $name: expected rejection, but it passed"
            elif ! printf '%s' "$out" | grep -qF "$want"; then
                fails=$((fails + 1))
                say "FAIL [$label] $name: rejected for the wrong reason: $out"
            fi
        fi
    done
}

body="model-router answers 503 at once while console-mode holds Strata, so
heavy now falls back to heartbeat's Gemma instead of failing for the
whole gaming session."

mk() { printf '%s\n\n%s\n' "$1" "$body"; }

# The guide's own example message.
printf 'feat(litellm): fall back from heavy to light while ixian is gaming\n\n%s\n' "$body" > "$dir/good_guide_example"
check good_guide_example pass "" "$dir/good_guide_example"

# Good messages the rules must not trip over.
for c in \
    "good_no_scope|chore: bump the flake lock" \
    "good_breaking|feat(registry)!: drop the retired number space" \
    "good_scope_digits|fix(eval-diff): pin the revision stamp in the comparison" \
    "good_scope_dash|docs(persistence-helpers): name the three cases" \
    "good_word_in_type|fix(eval-diff): keep the value comparison in one pass" \
    "good_generated_word|docs(registry): refresh the generated listing" \
    "good_brand_prose|chore(gitignore): ignore the .claude directory" \
    "good_colon_in_summary|fix(litellm): keep the fallback for model: heavy" \
    "good_scope_colon|feat(mentat): route grafana: through the gateway" \
    "good_acronym_summary|feat(mcp): expose the Grafana MCP tools" \
    "good_number_scope|fix(9090): keep the port option read-only" \
    "good_trailing_words|test(registry): cover the borrowed identity case" \
    "good_comma_list|feat(litellm): name Qwen sizes, keep no fallback" \
    "good_body_question|fix(caretaker): answer the SOA query over tailscale" \
    "good_body_semicolon|refactor(fleet): build every host from one table; drop the copies"
do
    name=$(printf '%s' "$c" | cut -d'|' -f1)
    summary=$(printf '%s' "$c" | cut -d'|' -f2)
    mk "$summary" > "$dir/$name"
    check "$name" pass "" "$dir/$name"
done

# Good bodies that look like trailers or carry the words a keyword rule would
# have matched.
# shellcheck disable=SC2016
printf 'docs(registry): describe how the listing is written\n\n%s\n\nNote: the listing is generated by `just registry`.\n\n- Model: Strata on ixian through its Caddy endpoint\n\nClaude Code loads the same file other agents read.\n\nSigned-off-by: nobody, because this repo uses no such trailer.\n' "$body" > "$dir/good_lookalike_body"
check good_lookalike_body pass "" "$dir/good_lookalike_body"
printf 'feat(matrix): keep the sender name the service defaults to\n\n%s\n\nThe upstream default is "Authentication Service" <root@localhost>, which is not an author.\n' "$body" > "$dir/good_localpart_email"
check good_localpart_email pass "" "$dir/good_localpart_email"
# A block quote of a tool's own signature line is still an attribution line, so
# it is rejected rather than waved through as prose.
printf 'chore(deps): bump the flake lock\n\n%s\n\nUpstream now writes the release as\n\n> Generated with [Claude Code](https://claude.ai/code)\n\nand that quote is not our own attribution.\n' "$body" > "$dir/bad_quoted_attribution"
check bad_quoted_attribution reject "co-author attribution" "$dir/bad_quoted_attribution"
# A squash message's commit list is body text that quotes other commits'
# summaries, which are themselves Conventional Commits.
printf 'feat(mcp): route the Grafana tools through mentat\n\n%s\n\n* commit %s\n' "$body" "'abc1234: feat(mcp): add the gateway'" > "$dir/good_squash_list_body"
check good_squash_list_body pass "" "$dir/good_squash_list_body"

# Summary length boundary: 72 passes, 73 and 74 do not.
prefix='feat(registry): '
# shellcheck disable=SC2183
pad=$(printf '%*s' $((72 - ${#prefix})) | tr ' ' 'x')
printf '%s%s\n\n%s\n' "$prefix" "$pad" "$body" > "$dir/good_72"
check good_72 pass "" "$dir/good_72"
printf '%s%sxx\n\n%s\n' "$prefix" "$pad" "$body" > "$dir/bad_74"
check bad_74 reject "summary is 74 characters" "$dir/bad_74"
printf '%s%sx\n\n%s\n' "$prefix" "$pad" "$body" > "$dir/bad_73"
check bad_73 reject "summary is 73 characters" "$dir/bad_73"

# Accepted gap: a summary that merely reads like a merge commit passes, so that
# amending an older merge commit is not blocked.
printf "Merge branch 'some-branch-name-that-is-long-but-not-a-commit-type'\n" > "$dir/good_merge_shape"
check good_merge_shape pass "" "$dir/good_merge_shape"
printf '%s\n\n%s\n' "Merge the Registry migration into main" "$body" > "$dir/good_merge_shaped_by_hand"
check good_merge_shaped_by_hand pass "" "$dir/good_merge_shaped_by_hand"
printf 'Merge into the Registry migration as a summary\n\n%s\n' "$body" > "$dir/good_merge_word"
check good_merge_word pass "" "$dir/good_merge_word"

# Bad summaries, one per rule.
mk "add a commit message hook" > "$dir/bad_no_type"
check bad_no_type reject "unknown type" "$dir/bad_no_type"
mk "feature(hooks): check commit messages" > "$dir/bad_type"
check bad_type reject "unknown type" "$dir/bad_type"
mk "Feat(hooks): check commit messages" > "$dir/bad_type_case"
check bad_type_case reject "unknown type" "$dir/bad_type_case"
mk "build(hooks): check commit messages" > "$dir/bad_type_unlisted"
check bad_type_unlisted reject "unknown type" "$dir/bad_type_unlisted"
mk "hooks: check commit messages" > "$dir/bad_scope_as_type"
check bad_scope_as_type reject "unknown type" "$dir/bad_scope_as_type"
mk "feat hooks: check commit messages" > "$dir/bad_no_colon"
check bad_no_colon reject "unknown type" "$dir/bad_no_colon"
mk "feat(hooks check commit messages" > "$dir/bad_unclosed_scope"
check bad_unclosed_scope reject "unclosed scope" "$dir/bad_unclosed_scope"
mk "feat(): check commit messages" > "$dir/bad_empty_scope"
check bad_empty_scope reject "empty scope" "$dir/bad_empty_scope"
mk "feat(hooks)check commit messages" > "$dir/bad_missing_colon"
check bad_missing_colon reject "no colon after the type" "$dir/bad_missing_colon"
printf '%s\n\n%s\n' "feat(hooks):check commit messages" "$body" > "$dir/bad_no_space"
check bad_no_space reject "no space after the colon" "$dir/bad_no_space"
mk "feat(hooks): check commit messages." > "$dir/bad_period"
check bad_period reject "ends in a period" "$dir/bad_period"
mk "feat(hooks): check commit messages.." > "$dir/bad_two_periods"
check bad_two_periods reject "ends in a period" "$dir/bad_two_periods"
mk "feat(hooks): Check commit messages" > "$dir/bad_upper"
check bad_upper reject "lowercase" "$dir/bad_upper"
mk "feat(hooks): 12 new rules" > "$dir/bad_digit"
check bad_digit reject "lowercase" "$dir/bad_digit"
mk "feat(hooks): -- dash is not a summary" > "$dir/bad_dash_start"
check bad_dash_start reject "lowercase" "$dir/bad_dash_start"

# Bad bodies.
printf 'feat(hooks): check commit messages\n' > "$dir/bad_no_body"
check bad_no_body reject "empty body" "$dir/bad_no_body"
printf 'feat(hooks): check commit messages\n\n' > "$dir/bad_empty_body"
check bad_empty_body reject "empty body" "$dir/bad_empty_body"
printf 'feat(hooks): check commit messages\n%s\n' "$body" > "$dir/bad_no_blank"
check bad_no_blank reject "blank line" "$dir/bad_no_blank"
printf '\n\n' > "$dir/bad_empty_message"
check bad_empty_message reject "no summary line" "$dir/bad_empty_message"
printf '# Please enter the commit message for your changes.\n# All lines beginning with # will be ignored.\n' > "$dir/bad_comments_only"
check bad_comments_only reject "no summary line" "$dir/bad_comments_only"

# Attribution, in the shapes the tools write.
mk_with() { printf '%s\n\n%s\n\n%s\n' "$1" "$body" "$2"; }
mk_with "feat(hooks): check commit messages" "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>" > "$dir/bad_trailer_coauthor"
check bad_trailer_coauthor reject "co-author attribution" "$dir/bad_trailer_coauthor"
# Git keeps '#' lines in a message given with -m or -F, so a trailer written as
# a comment line still lands in the commit and is checked.
mk_with "feat(hooks): check commit messages" "# Co-Authored-By: Claude <noreply@anthropic.com>" > "$dir/bad_trailer_as_comment"
check bad_trailer_as_comment reject "co-author attribution" "$dir/bad_trailer_as_comment"
mk_with "feat(hooks): check commit messages" "Co-authored-by: Claude <noreply@anthropic.com>" > "$dir/bad_trailer_lower"
check bad_trailer_lower reject "co-author attribution" "$dir/bad_trailer_lower"
mk_with "feat(hooks): check commit messages" "Co-Authored-By: Masood <mahmed991@gmail.com>" > "$dir/bad_trailer_human"
check bad_trailer_human reject "co-author attribution" "$dir/bad_trailer_human"
mk_with "feat(hooks): check commit messages" "Generated-by: Claude Code" > "$dir/bad_trailer_generated"
check bad_trailer_generated reject "co-author attribution" "$dir/bad_trailer_generated"
mk_with "feat(hooks): check commit messages" "Generated-by: Aider" > "$dir/bad_trailer_aider"
check bad_trailer_aider reject "co-author attribution" "$dir/bad_trailer_aider"
mk_with "feat(hooks): check commit messages" "AI-assisted-by: gpt-5" > "$dir/bad_trailer_ai"
check bad_trailer_ai reject "co-author attribution" "$dir/bad_trailer_ai"
mk_with "feat(hooks): check commit messages" "Assisted-by: Copilot" > "$dir/bad_trailer_assisted"
check bad_trailer_assisted reject "co-author attribution" "$dir/bad_trailer_assisted"
mk_with "feat(hooks): check commit messages" "Model: claude-opus-4-8" > "$dir/bad_trailer_model"
check bad_trailer_model reject "co-author attribution" "$dir/bad_trailer_model"
mk_with "feat(hooks): check commit messages" "Co-developed-by: someone" > "$dir/bad_trailer_codev"
check bad_trailer_codev reject "co-author attribution" "$dir/bad_trailer_codev"
mk_with "feat(hooks): check commit messages" "Signed-off-by: Masood Ahmed <mahmed991@gmail.com>" > "$dir/bad_signed_email"
check bad_signed_email reject "authored email" "$dir/bad_signed_email"
mk_with "feat(hooks): check commit messages" "Reviewed-by: someone <mahmed991@gmail.com>" > "$dir/bad_reviewed_email"
check bad_reviewed_email reject "authored email" "$dir/bad_reviewed_email"
mk_with "feat(hooks): check commit messages" "noreply at a machine, no angle brackets" > "$dir/bad_noreply_words"
check bad_noreply_words reject "authored email" "$dir/bad_noreply_words"
printf 'feat(hooks): check commit messages <mahmed991@gmail.com>\n\n%s\n' "$body" > "$dir/bad_email_summary"
check bad_email_summary reject "authored email" "$dir/bad_email_summary"
printf 'feat(hooks): check commit messages\n\n%s\n\nGenerated with [Claude Code](https://claude.com/claude-code)\n\nCo-Authored-By: Claude <noreply@anthropic.com>\n' "$body" > "$dir/bad_claude_block"
check bad_claude_block reject "co-author attribution" "$dir/bad_claude_block"

# The scissors line Git writes for --verbose: everything under it is the staged
# diff, which Git drops from the commit, so it is not the message. A diff line
# must not become the summary, and a committed file's own attribution or address
# must not be read as the commit's.
printf 'feat(hooks): check a message carrying the verbose block\n\n%s\n\n# ------------------------ >8 ------------------------\n# Do not modify or remove the line above.\n# Everything below it will be ignored.\ndiff --git a/git-hooks/commit-msg b/git-hooks/commit-msg\n--- a/git-hooks/commit-msg\n+++ b/git-hooks/commit-msg\n@@ -1,2 +1,3 @@\n email=<[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}>\n+Co-Authored-By: Claude <noreply@anthropic.com>\n' "$body" > "$dir/good_verbose_block"
check good_verbose_block pass "" "$dir/good_verbose_block"
printf '\n# Please enter the commit message for your changes.\n# Changes to be committed:\n#\tmodified:   note.txt\n# ------------------------ >8 ------------------------\n# Everything below it will be ignored.\ndiff --git a/note.txt b/note.txt\n@@ -1,1 +1,2 @@\n line one\n+Co-Authored-By: Claude <noreply@anthropic.com>\n' > "$dir/bad_verbose_empty"
check bad_verbose_empty reject "no summary line" "$dir/bad_verbose_empty"

# CRLF line endings.
printf 'feat(hooks): check commit messages.\r\n\r\n%s\r\n' "$body" > "$dir/bad_crlf_period"
check bad_crlf_period reject "ends in a period" "$dir/bad_crlf_period"
printf 'feat(hooks): check commit messages\r\n\r\nCo-Authored-By: Claude <noreply@anthropic.com>\r\n' > "$dir/bad_crlf_trailer"
check bad_crlf_trailer reject "co-author attribution" "$dir/bad_crlf_trailer"
printf 'feat(hooks): check commit messages\r\n\r\n%s\r\n' "$body" > "$dir/good_crlf"
check good_crlf pass "" "$dir/good_crlf"

# The lowercase test must not depend on the caller's locale.
mk "feat(hooks): Check commit messages" > "$dir/bad_upper_locale"
# shellcheck disable=SC2086
for sh in $shells; do
    label=$sh
    [ "$sh" = "$dash" ] && label=dash
    for loc in C en_US.UTF-8 en_US.iso88591; do
        cases=$((cases + 1))
        if LC_ALL=$loc "$sh" "$hook" "$dir/bad_upper_locale" > /dev/null 2>&1; then
            fails=$((fails + 1))
            say "FAIL [$label] bad_upper_locale: passed under LC_ALL=$loc"
        fi
    done
done

say ""
say "commit-msg message cases: $cases, failures: $fails"
rm -rf "$dir"
message_fails=$fails
message_cases=$cases

# ---------------------------------------------------------------------------
# Pass 2: the hook driven through real Git commands in a scratch repo.
# ---------------------------------------------------------------------------

if ! command -v git > /dev/null 2>&1; then
    say "no git found: the Git-driven pass was skipped"
    [ "$message_fails" -eq 0 ] || exit 1
    exit 0
fi

work=$(mktemp -d)

ok() { # name command...
    name=$1
    shift
    cases=$((cases + 1))
    out=$("$@" 2>&1)
    status=$?
    if [ "$status" -ne 0 ]; then
        fails=$((fails + 1))
        say "FAIL $name: expected the commit to succeed, got: $out"
    fi
}

no() { # name expected-reason command...
    name=$1
    want=$2
    shift 2
    cases=$((cases + 1))
    out=$("$@" 2>&1)
    status=$?
    if [ "$status" -eq 0 ]; then
        fails=$((fails + 1))
        say "FAIL $name: expected rejection, but the commit went through"
    elif ! printf '%s' "$out" | grep -qF "$want"; then
        fails=$((fails + 1))
        say "FAIL $name: rejected for the wrong reason: $out"
    fi
}

cd "$work" || exit 1
git init -q .
git config user.name tester
git config user.email tester@example.com
git config core.hooksPath "$repo/git-hooks"
# Never let a real editor block the run: an empty message is Git's own abort
# path, checked separately below.
export EDITOR=true VISUAL=true GIT_EDITOR=true

# A commit attempt needs something staged, or Git errors before the hook runs
# and the test proves nothing. Each attempt stages one more line.
stage_n=0
stage() {
    stage_n=$((stage_n + 1))
    printf 'stage %s\n' "$stage_n" > stage.txt
    git add stage.txt
}

printf 'one\n' > f.txt
git add f.txt
goodbody="The guide already states these rules, so a hook can enforce them
instead of leaving them to review."
printf 'feat(hooks): add the commit message hook\n\n%s\n' "$goodbody" > m.txt
ok good_commit_with_file git commit -q -F m.txt

printf 'two\n' > g.txt
git add g.txt
printf 'fix(hooks): name the rule that failed\n\n%s\n' "$goodbody" > m.txt
ok good_commit_2 git commit -q -F m.txt

# Each summary rule, through a real commit.
stage
printf 'fix(hooks): name the rule that failed.\n\n%s\n' "$goodbody" > m.txt
no bad_period "ends in a period" git commit -q -F m.txt
stage
printf 'fix(hooks): Name the rule that failed\n\n%s\n' "$goodbody" > m.txt
no bad_upper "lowercase" git commit -q -F m.txt
stage
printf 'style(hooks): name the rule\n\n%s\n' "$goodbody" > m.txt
no bad_type "unknown type" git commit -q -F m.txt
stage
printf 'fix(hooks): %s\n\n%s\n' "name the rule that failed when a commit message breaks one of the guide rules" "$goodbody" > m.txt
no bad_long "characters" git commit -q -F m.txt
stage
printf 'fix(hooks): name the rule that failed\n%s\n' "$goodbody" > m.txt
no bad_no_blank "blank line" git commit -q -F m.txt
stage
printf 'fix(hooks): name the rule that failed\n' > m.txt
no bad_no_body "empty body" git commit -q -F m.txt
stage
printf 'Merge the hook into main\n\n%s\n' "$goodbody" > m.txt
ok merge_shaped_summary git commit -q -F m.txt
stage
printf 'fix(hooks): name the rule that failed\n\n%s\n\nCo-Authored-By: Claude <noreply@anthropic.com>\n' "$goodbody" > m.txt
no bad_trailer "co-author attribution" git commit -q -F m.txt
stage
printf 'fix(hooks): name the rule that failed\n\n%s\n\nGenerated with [Claude Code](https://claude.com/claude-code)\n' "$goodbody" > m.txt
no bad_signature_line "co-author attribution" git commit -q -F m.txt

# Git's own bypass still works.
stage
ok bypass git commit -q --no-verify -m 'fix(hooks): Name the rule that failed'

# -m on the command line is checked too, and --amend re-checks.
stage
no bad_m_period "ends in a period" git commit -q -m 'fix(hooks): name the rule that failed.' -m "$goodbody"
stage
no bad_amend "ends in a period" git commit -q --amend -m 'fix(hooks): amend the message.' -m "$goodbody"

# The interactive path: Git hands the hook the message file with its comment
# block still in it, so a bad message typed into the editor is still caught and
# a good one is still accepted.
editor=$work/editor
# shellcheck disable=SC2016
printf '%s\n' '#!/bin/sh' 'printf "fix(hooks): name the rule\n\nbody text for the editor case\n" >> "$1"' 'exit 0' > "$editor"
chmod +x "$editor"
stage
GIT_EDITOR=$editor EDITOR=$editor VISUAL=$editor ok editor_good git commit -q
# shellcheck disable=SC2016
printf '%s\n' '#!/bin/sh' 'printf "fix(hooks): name the rule.\n\nbody text for the editor case\n" >> "$1"' 'exit 0' > "$editor"
stage
GIT_EDITOR=$editor EDITOR=$editor VISUAL=$editor no editor_bad "ends in a period" git commit -q

# An empty message left by an editor commits nothing, whichever side stops it.
stage
cases=$((cases + 1))
before=$(git rev-parse -q --verify HEAD 2>/dev/null)
out=$(GIT_EDITOR=true EDITOR=true VISUAL=true git commit -q 2>&1)
after=$(git rev-parse -q --verify HEAD 2>/dev/null)
if [ "$before" != "$after" ]; then
    fails=$((fails + 1))
    say "FAIL editor_empty: an empty message created a commit: $out"
fi

# A merge Git completes for itself, with merge.log on so the message carries a
# commit list rather than a bare summary.
git config merge.log true
git checkout -q -b side
printf 'side\n' > h.txt
git add h.txt
printf 'feat(side): add h on the side branch\n\n%s\n' "$goodbody" > m.txt
ok side_commit git commit -q -F m.txt
git checkout -q main 2>/dev/null || git checkout -q master
printf 'three\n' > f.txt
git add f.txt
printf 'fix(main): edit f on main\n\n%s\n' "$goodbody" > m.txt
ok main_commit git commit -q -F m.txt
ok clean_merge git merge --no-ff -q side
cases=$((cases + 1))
if ! git log -1 --format=%s | grep -qi '^Merge'; then
    fails=$((fails + 1))
    say "FAIL clean_merge_message: $(git log -1 --format=%s)"
fi
cases=$((cases + 1))
if git log -1 --format=%B | grep -qE '^(fix|feat|chore|docs|test|perf|refactor)\('; then
    fails=$((fails + 1))
    say "FAIL clean_merge_message: a merge commit was forced into the guide shape"
fi

# A merge with a conflict, committed after resolving it.
git checkout -q -b conflicting
printf 'conflict\n' > f.txt
git add f.txt
printf 'fix(conflict): edit f on the conflicting branch\n\n%s\n' "$goodbody" > m.txt
ok conflict_commit git commit -q -F m.txt
git checkout -q main 2>/dev/null || git checkout -q master
printf 'main edit\n' > f.txt
git add f.txt
printf 'fix(main2): edit f again on main\n\n%s\n' "$goodbody" > m.txt
ok main2_commit git commit -q -F m.txt
cases=$((cases + 1))
out=$(git merge --no-ff conflicting 2>&1)
if ! printf '%s' "$out" | grep -qi 'CONFLICT'; then
    fails=$((fails + 1))
    say "FAIL conflict_setup: no conflict produced: $out"
fi
printf 'resolved\n' > f.txt
git add f.txt
ok conflict_merge_commit git commit --no-edit -q
cases=$((cases + 1))
if ! git log -1 --format=%s | grep -qi '^Merge'; then
    fails=$((fails + 1))
    say "FAIL conflict_merge_message: $(git log -1 --format=%s)"
fi

# A revert of the merge commit (mainline 1, the form Git requires for a merge)
# and a revert of an ordinary commit, which Git writes as 'Revert "..."' and,
# when it undoes a revert, as 'Reapply "... "'.
ok revert_merge git revert --no-edit -m 1 HEAD
ok revert_plain git revert --no-edit "$(git log --no-merges -1 --format=%H)"
cases=$((cases + 1))
if ! git log -1 --format=%s | grep -qiE '^(revert|reapply) "'; then
    fails=$((fails + 1))
    say "FAIL revert_message_shape: $(git log -1 --format=%s)"
fi
ok reapply_revert git revert --no-edit "$(git log --no-merges -1 --format=%H)"
cases=$((cases + 1))
if ! git log -1 --format=%s | grep -qiE '^(revert|reapply) "'; then
    fails=$((fails + 1))
    say "FAIL reapply_message_shape: $(git log -1 --format=%s)"
fi
ok reapply_again git revert --no-edit "$(git log --no-merges -1 --format=%H)"
cases=$((cases + 1))
if ! git log -1 --format=%s | grep -qiE '^(revert|reapply) "'; then
    fails=$((fails + 1))
    say "FAIL reapply_message_shape2: $(git log -1 --format=%s)"
fi

# A fixup commit and a squash commit, applied through an autosquash rebase.
printf 'four\n' > k.txt
git add k.txt
printf 'fix(hooks): the message rule is the point\n\n%s\n' "$goodbody" > m.txt
ok fixup_target git commit -q -F m.txt
printf 'five\n' > k.txt
git add k.txt
ok fixup_commit git commit -q --fixup HEAD
cases=$((cases + 1))
if ! git log -1 --format=%s | grep -qi '^fixup!'; then
    fails=$((fails + 1))
    say "FAIL fixup_shape: $(git log -1 --format=%s)"
fi
ok fixup_rebase git rebase -q --autosquash HEAD~2
cases=$((cases + 1))
if git log --format=%s -3 | grep -q '^Fixup!'; then
    fails=$((fails + 1))
    say "FAIL fixup_rebase: the fixup commit survived the rebase: $(git log --format=%s -3 | tr '\n' ' ')"
fi
printf 'six\n' > k.txt
git add k.txt
printf 'feat(hooks): keep the message rules in one file\n\n%s\n' "$goodbody" > m.txt
ok squash_target git commit -q -F m.txt
printf 'seven\n' > k.txt
git add k.txt
ok squash_commit git commit -q --squash HEAD
cases=$((cases + 1))
if ! git log -1 --format=%s | grep -qi '^squash!'; then
    fails=$((fails + 1))
    say "FAIL squash_shape: $(git log -1 --format=%s)"
fi
ok squash_rebase git rebase -q --autosquash HEAD~2
cases=$((cases + 1))
if git log --format=%s -3 | grep -q '^Squash!'; then
    fails=$((fails + 1))
    say "FAIL squash_rebase: the squash commit survived the rebase: $(git log --format=%s -3 | tr '\n' ' ')"
fi

# A conflicted cherry-pick leaves MERGE_MSG holding the original commit's
# message, so a commit made while resolving it is exempt. Checked here so the
# gap in the hook comment is known rather than assumed.
git checkout -q main 2>/dev/null || git checkout -q master
printf 'gap base\n' > g.txt
git add g.txt
ok gap_base git commit -q -m "chore(gap): set up the conflicted cherry-pick case" -m "$goodbody"
gap_head=$(git rev-parse HEAD)
git checkout -q -b gapside
printf 'gap side edit\n' > g.txt
git commit -qam "chore(gapside): edit g on the side branch" -m "$goodbody"
git checkout -q main 2>/dev/null || git checkout -q master
printf 'gap main edit\n' > g.txt
git commit -qam "chore(gapmain): edit g again on main" -m "$goodbody"
git cherry-pick gapside > /dev/null 2>&1
printf 'gap resolved\n' > g.txt
git add g.txt
cases=$((cases + 1))
if ! out=$(git commit -q -m 'a summary that matches none of the rules at all' 2>&1); then
    fails=$((fails + 1))
    say "FAIL cherry_pick_gap: a commit made during a conflicted cherry-pick was checked: $out"
fi
git cherry-pick --quit 2>/dev/null || true
git reset -q --hard "$gap_head" || true
git branch -q -D gapside 2>/dev/null || true

# A trailer written as a comment line: Git keeps '#' lines in a message given
# with -m or -F, so it has to be checked rather than skipped with the comments.
stage
printf 'fix(hooks): name the rule that failed\n\n%s\n\n# Co-Authored-By: Claude <noreply@anthropic.com>\n' "$goodbody" > m.txt
no bad_comment_trailer "co-author attribution" git commit -q -F m.txt
ok comment_stored_by_git git commit -q --no-verify -F m.txt
cases=$((cases + 1))
if ! git log -1 --format=%B | grep -q '^# Co-Authored-By'; then
    fails=$((fails + 1))
    say "FAIL comment_stored_by_git: Git dropped the comment line, so checking comments proves nothing"
fi
git reset -q --hard HEAD~1

# A commit made with -e --verbose: Git writes the staged diff under the scissors
# line and drops that block from the commit. The file being committed quotes a
# trailer and an address, so a hook that read the diff as the message would
# reject its own commit.
printf 'Co-Authored-By: Claude <noreply@anthropic.com>\nroot@example.com\n' > quote.txt
git add quote.txt
ok quote_commit git commit -q -m "test(hooks): commit a file that quotes a trailer" -m "The file is the fixture the comment-line rule needs."
printf 'a new line that changes the file\n' >> quote.txt
verbose_editor=$work/ved.sh
# shellcheck disable=SC2016
printf '#!/bin/sh\n{ printf "fix(hooks): add a line to the file that quotes a trailer\\n\\nthe quoted lines are the fixture\\n"; cat "$1"; } > "$1.new"\nmv "$1.new" "$1"\nexit 0\n' > "$verbose_editor"
chmod +x "$verbose_editor"
GIT_EDITOR=$verbose_editor ok verbose_commit git commit -q -a -e --verbose
cases=$((cases + 1))
if ! git log -1 --format=%B | grep -q 'quotes a trailer'; then
    fails=$((fails + 1))
    say "FAIL verbose_commit: the message the editor wrote did not survive: $(git log -1 --format=%B)"
fi
cases=$((cases + 1))
if git log -1 --format=%B | grep -q 'noreply'; then
    fails=$((fails + 1))
    say "FAIL verbose_commit: Git kept the verbose diff block in the commit message"
fi
export GIT_EDITOR=true
stage
printf 'fix(hooks): name the rule that failed\n\n%s\n\nCo-Authored-By: Claude <noreply@anthropic.com>\n' "$goodbody" > m.txt
no bad_trailer_again "co-author attribution" git commit -q -F m.txt

# Commits really were blocked: the bad attempts above left no trace.
cases=$((cases + 1))
if git log --format='%s' | grep -qiE 'Co-Authored-By|noreply'; then
    fails=$((fails + 1))
    say "FAIL nothing_leaked: a rejected message reached the history"
fi
cases=$((cases + 1))
if git log --format=%s | grep -qE '[.]$'; then
    fails=$((fails + 1))
    say "FAIL nothing_leaked: a summary ending in a period reached the history"
fi

say ""
say "commit-msg git cases: $((cases - message_cases)), failures: $((fails - message_fails))"
say "commit-msg hook: $cases cases, $fails failures"
rm -rf "$work"
[ "$fails" -eq 0 ] || exit 1
