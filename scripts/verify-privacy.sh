#!/bin/sh
# Public-hygiene check: this repo is public, so it carries infrastructure, not
# identities. Run by `just preflight` over tracked files, and by hand over a
# draft before it is posted to GitHub.
#
#   ./scripts/verify-privacy.sh                tracked files (preflight, CI)
#   ./scripts/verify-privacy.sh --text FILE    a draft about to be posted as an
#                                              issue or PR body or comment
#
# Rules over tracked files:
#
# 1. No free-mail address anywhere. That is how a person is reachable away from
#    the grid, and a homelab repo has no need for one: an address in a runbook
#    links a household to the hosts it describes. A line opts out with a
#    `privacy-allow: <reason>` marker on that same line.
# 2. No address on the family domain (family= below) in documentation, which
#    means docs/ and the top-level *.md and *.org. machines/ and modules/ are
#    exempt because there an address is an account's own setting rather than
#    prose about it. They are still public text: use a placeholder there when
#    the value is not what the account really uses.
#
# In --text mode both rules apply to the draft, plus a warning (not a failure)
# for any full 36-char id: that is the shape an OpenCloud user or Space id has,
# and posted evidence truncates it to 8 hex instead.
#
# Limits: a grep, not a scanner. It cannot tell a personal name, a personal file
# path or a username from infrastructure vocabulary, so that judgment stays with
# the author and the review. The half it can enforce mechanically is here so the
# rest is the only thing a reader has to look for.

set -u

free='[A-Za-z0-9._%+-]+@(gmail|googlemail|proton|protonmail|outlook|hotmail|live|yahoo|icloud|me|mail|gmx|zoho|aol|fastmail|hey)\.(com|me|io|net)'
family='[A-Za-z0-9._%+-]+@ahmedmasood\.com'
uuid='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'

fails=0
warns=0

say() { printf '%s\n' "$*"; }

# Drop lines whose only purpose is naming the rule (this file, the guidance doc).
without_marker() { grep -v 'privacy-allow' || true; }

# Documentation means docs/, or a *.md / *.org at the top of the repo.
in_docs() {
    case "$1" in
        docs/*) return 0 ;;
        */*) return 1 ;;
        *.md|*.org) return 0 ;;
    esac
    return 1
}

report() { # rule label, grep -n output
    [ -z "$2" ] && return 0
    say "$1:"
    printf '%s\n' "$2" | while read -r line; do
        printf '  %s\n' "$line"
    done
    fails=$((fails + $(printf '%s\n' "$2" | grep -c .)))
}

if [ "${1:-}" = '--help' ]; then
    sed -n '2,29p' "$0"
    exit 0
fi

if [ "${1:-}" = '--text' ]; then
    draft=${2:-}
    if [ -z "$draft" ] || [ ! -f "$draft" ]; then
        say "usage: $0 --text FILE"
        exit 2
    fi
    report 'free-mail address in a draft about to be posted (rule 1)' \
        "$(grep -nE "$free" "$draft" | without_marker)"
    report 'family-domain address in a draft about to be posted (rule 2)' \
        "$(grep -nE "$family" "$draft" | without_marker)"
    ids=$(grep -nE "$uuid" "$draft" | without_marker)
    if [ -n "$ids" ]; then
        say 'full 36-char ids in a draft (warning: truncate to 8 hex before posting):'
        printf '%s\n' "$ids" | while read -r line; do
            printf '  %.90s\n' "$line"
        done
        warns=$(printf '%s\n' "$ids" | grep -c .)
    fi
    if [ "$fails" -gt 0 ]; then
        say "$fails blocking hit(s): de-identify the draft (docs/agents/issue-tracker.md)."
        exit 1
    fi
    say "draft clean ($warns id warning(s))."
    exit 0
fi

# The working tree's tracked files: what preflight and the pre-push hook check.
report 'free-mail address in a tracked file (rule 1)' \
    "$(git grep -nE "$free" -- . | without_marker)"

family_in_docs=$(git grep -nE "$family" -- . | without_marker | while read -r line; do
    path=${line%%:*}
    if in_docs "$path"; then
        printf '%s\n' "$line"
    fi
done)
report 'family-domain address in documentation (rule 2)' "$family_in_docs"

if [ "$fails" -gt 0 ]; then
    say "$fails blocking hit(s). Remove the identity, or mark the line 'privacy-allow: <reason>'."
    exit 1
fi
say 'privacy check clean.'
