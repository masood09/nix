#!/bin/sh
# Show how a CI run is going, one line per job. Takes a branch or a run's ID, and
# defaults to the current branch's newest run, or main's if it has none.
set -eu

newest() {
  gh run list --workflow CI --branch "$1" --limit 1 --json databaseId --jq '.[0].databaseId // empty'
}

case "${1:-}" in
  "")
    branch=$(git branch --show-current)
    run=$(newest "${branch:-main}")
    [ -n "$run" ] || run=$(newest main)
    ;;
  *[!0-9]*) run=$(newest "$1") ;;
  *) run=$1 ;;
esac
if [ -z "$run" ]; then
  echo "No CI run found." >&2
  exit 1
fi

gh api "repos/{owner}/{repo}/actions/runs/$run" \
  --jq '"\(.head_branch): \(.display_title)\n\(.conclusion // .status)  \(.html_url)\n"'

# A host's job says what it is doing by the step it is on.
# shellcheck disable=SC2016
gh api --paginate "repos/{owner}/{repo}/actions/runs/$run/jobs?per_page=100" --jq '
  def step(name): [(.steps // [])[] | select(.name | startswith(name))][0];
  .jobs[]
  | (if .status == "completed" then
       if .conclusion == "failure" then "failed"
       elif .conclusion != "success" then .conclusion
       elif (.name | startswith("Build ")) and step("Build ").conclusion == "skipped" then "skipped, already in the cache"
       elif (.name | startswith("Build ")) then "built"
       else "passed" end
     elif .status != "in_progress" then "waiting"
     elif step("Upload ").status == "in_progress" then "uploading"
     elif step("Build ").status == "in_progress" then "building"
     else "running" end) as $state
  | (if .status == "completed" then (.completed_at | fromdate) elif .status == "in_progress" then now else null end) as $end
  | (if $end == null then "" else (($end - (.started_at | fromdate)) / 60 | floor | tostring) + " min" end) as $time
  | [(.name | sub("^Build "; "")), $state, $time] | @tsv' |
  column -t -s "$(printf '\t')"
