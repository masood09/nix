#!/usr/bin/env bash
# Renovate config check: runs the real Renovate over a copy of this repo, in
# local platform and dry-run mode, and fails when Renovate reports a config
# error. A rule the bot cannot read makes the hosted bot stop opening pull
# requests for the whole repo, and nothing else in CI notices (#281, #283).
# Run by `just test`; not by preflight, since it needs the network.
#
#   ./scripts/verify-renovate.sh
#
# Renovate exits 0 whether the config is valid or not, so the verdict comes
# from its JSON log: the "Repository finished" record's `result` (absent on a
# clean run, "config-validation" on a bad config, "external-host-error" when a
# registry could not be reached) and the `configError` record carrying the
# message the bot would file. Two fixtures in scripts/tests/renovate/ go
# through the same path on every run, so the check proves it still fails on a
# bad rule (invalid/) and passes a good one (valid/).
#
# Renovate comes from the locked nixpkgs. Its version and its log wording are
# coupled to this script: see docs/agents/tech-debt.md.

set -euo pipefail

root=$(git rev-parse --show-toplevel)
fixtures="$root/scripts/tests/renovate"
coupling="This check reads Renovate's JSON log (the 'Repository finished' record and its result, and 'configError' records); a nixpkgs bump may have changed Renovate. See docs/agents/tech-debt.md."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
	printf '%s\n' "$*" >&2
	exit 1
}

command -v jq > /dev/null || fail "jq not found: the Renovate config check cannot read Renovate's log without it."

# stderr stays apart from the path: on a dirty tree Nix warns there.
if ! renovate=$(nix --extra-experimental-features 'nix-command flakes' build --no-link --print-out-paths --inputs-from "$root" nixpkgs#renovate 2> "$work/nix-build.log"); then
	tail -n 20 "$work/nix-build.log" >&2
	fail "Could not build renovate from the locked nixpkgs, so the Renovate config check did not run."
fi
renovate="$renovate/bin/renovate"
[ -x "$renovate" ] || fail "No bin/renovate in the nixpkgs package, so the Renovate config check did not run: the package layout changed."

# Copies the tracked files of the repo (or every file of a fixture) into a new
# directory and runs Renovate there. Its base directory, home, cache and
# global config file sit outside the copy, so the copy is all it reads as the
# repo and the working tree is never written. Sets `outcome` to ok, config,
# network or crashed, and `detail` to what the log says about it.
run_renovate() {
	local name=$1 source=$2
	local repo="$work/$name/repo" base="$work/$name/base" log="$work/$name/renovate.log"
	mkdir -p "$repo" "$base/home"
	if [ "$source" = repo ]; then
		# Tracked files only, as they are in the working tree, so an untracked
		# scratch file cannot change the verdict. A tracked file deleted in the
		# working tree is skipped rather than failing the copy.
		(cd "$root" && git ls-files -z | while IFS= read -r -d '' f; do
			if [ -e "$f" ] || [ -L "$f" ]; then printf '%s\0' "$f"; fi
		done | tar --null -T - -cf -) | tar -xf - -C "$repo"
	else
		cp -R "$source/." "$repo"
	fi
	# A config.js in the copy would be loaded and run as Renovate's global
	# config, so point it at an empty one outside the copy instead.
	printf '{}\n' > "$base/global.json"

	local code=0
	(
		cd "$repo"
		# Renovate reads every RENOVATE_* variable as config; none of the
		# caller's may reach this run, and no token is needed: without one,
		# Renovate skips GitHub-hosted dependencies (skipReason
		# github-token-required) instead of calling GitHub's API, so the
		# unauthenticated rate limit is never touched.
		while IFS= read -r var; do unset "$var"; done < <(compgen -e | grep '^RENOVATE_' || true)
		unset GITHUB_COM_TOKEN GITHUB_TOKEN
		export RENOVATE_BASE_DIR="$base" RENOVATE_CONFIG_FILE="$base/global.json" \
			HOME="$base/home" XDG_CACHE_HOME="$base/home/.cache" \
			LOG_FORMAT=json LOG_LEVEL=info
		timeout 600 "$renovate" --platform=local --dry-run=lookup
	) > "$log" 2>&1 || code=$?

	local finished
	finished=$(jq -R -r 'fromjson? | objects | select(.msg == "Repository finished") | .result // "ok"' "$log")
	detail=$(jq -R -r 'fromjson? | objects | .configError // empty | "\(.validationError): \(.validationMessage)"' "$log" | sort -u)

	if [ "$code" -ne 0 ] || [ -z "$finished" ]; then
		outcome=crashed
		detail="Renovate exited $code without finishing the repository. Last lines of its log:
$(tail -n 20 "$log")"
	elif [ "$finished" = config-validation ] || [ -n "$detail" ]; then
		outcome=config
	elif [ "$finished" = external-host-error ]; then
		outcome=network
		detail=$(jq -R -r 'fromjson? | objects | select(.level >= 40 and .err != null) | "\(.msg): \(.err.code // .err.message // "")"' "$log" | sort -u)
	elif [ "$finished" = ok ]; then
		outcome=ok
	else
		outcome=crashed
		detail="Renovate finished with result \"$finished\", which this check does not know."
	fi
}

errors=0

report() {
	printf '%s\n' "$1" >&2
	if [ -n "$detail" ]; then printf '%s\n' "$detail" | sed 's/^/    /' >&2; fi
	errors=$((errors + 1))
}

# A run that could not reach a registry says nothing about the config either
# way, and is reported as that rather than as a config error.
network() {
	report "Renovate could not reach a dependency registry ($1), so the config was not judged:"
}

run_renovate invalid "$fixtures/invalid"
case $outcome in
	config)
		if ! grep -q 'allowedVersions' <<< "$detail"; then
			report "The invalid fixture failed for another reason than its allowedVersions rule:"
		fi
		;;
	network) network "invalid fixture" ;;
	crashed) report "Renovate did not finish on the invalid fixture. $coupling" ;;
	ok)
		detail=""
		report "Renovate accepted the invalid fixture (scripts/tests/renovate/invalid), so this check can no longer catch a bad rule. $coupling" ;;
esac

run_renovate valid "$fixtures/valid"
case $outcome in
	ok) ;;
	config) report "Renovate rejected the valid fixture (scripts/tests/renovate/valid):" ;;
	network) network "valid fixture" ;;
	crashed) report "Renovate did not finish on the valid fixture. $coupling" ;;
esac

run_renovate repo repo
case $outcome in
	ok) ;;
	config) report "Renovate cannot read this repo's config, and the hosted bot would stop opening pull requests:" ;;
	network) network "this repo" ;;
	crashed) report "Renovate did not finish on this repo. $coupling" ;;
esac

[ "$errors" -eq 0 ]
