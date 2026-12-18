#!/usr/bin/env bash
# Comprehensive flake validation script
# Evaluates and checks the flake without building derivations

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

ERRORS=0

echo "🧪 Running comprehensive flake validation tests..."
echo ""

# 1. Quick syntax check
echo "1️⃣  Checking Nix syntax..."
if ! nix-instantiate --parse flake.nix > /dev/null 2>&1; then
    echo "❌ Syntax check failed"
    ERRORS=$((ERRORS + 1))
else
    echo "✅ Syntax check passed"
fi
echo ""

# 2. Flake metadata check
echo "2️⃣  Validating flake metadata..."
if ! nix --extra-experimental-features nix-command --extra-experimental-features flakes flake metadata --no-write-lock-file > /dev/null 2>&1; then
    echo "❌ Flake metadata validation failed"
    ERRORS=$((ERRORS + 1))
else
    echo "✅ Flake metadata valid"
fi
echo ""

# 3. Flake show (list outputs)
echo "3️⃣  Verifying flake outputs..."
if ! nix --extra-experimental-features nix-command --extra-experimental-features flakes flake show --no-write-lock-file > /dev/null 2>&1; then
    echo "❌ Flake show failed"
    ERRORS=$((ERRORS + 1))
else
    echo "✅ Flake outputs accessible"
fi
echo ""

# 4. Evaluate all host configurations
# Evaluate down to toplevel: that is where NixOS checks assertions and forces the
# whole module tree. Something shallow such as config.system.name passes even
# with a failed assertion. Hosts run one at a time to bound memory.
echo "4️⃣  Evaluating host configurations..."
HOSTS=$(nix eval --extra-experimental-features nix-command --extra-experimental-features flakes .#nixosConfigurations --apply 'x: builtins.attrNames x' --json 2>/dev/null | jq -r '.[]')
for host in $HOSTS; do
    if output=$(nix --extra-experimental-features nix-command --extra-experimental-features flakes eval --impure --raw ".#nixosConfigurations.${host}.config.system.build.toplevel.drvPath" 2>&1); then
        echo "✅ ${host} configuration evaluates"
    else
        echo "❌ ${host} configuration evaluation failed"
        printf '%s\n' "$output" | tail -n 20
        ERRORS=$((ERRORS + 1))
    fi
done
echo ""

# 5. The Registry over the fleet: every number any NixOS host opens or pins is in
# the Registry, and every Registry-backed option is written the way the Registry
# helper writes it. Evaluating the check judges the whole fleet; nothing is built,
# so this also works from a machine that cannot build for x86_64-linux.
echo "5️⃣  Checking the Registry across the fleet..."
if output=$(nix --extra-experimental-features nix-command --extra-experimental-features flakes eval --raw .#checks.x86_64-linux.registry.drvPath 2>&1); then
    echo "✅ Registry holds every opened port and pinned ID, and every Registry-backed option matches its identity"
else
    echo "❌ Registry check failed"
    # The failures if either check reported them, else whatever stopped it. awk is
    # used because the report heading is not the first line of the error.
    report=$(printf '%s\n' "$output" | awk '/Registry coverage:|Registry options:/{seen=1} seen')
    printf '%s\n' "${report:-$(printf '%s\n' "$output" | tail -n 20)}"
    ERRORS=$((ERRORS + 1))
fi
echo ""

# 6. The revision stamp pin `just eval-diff` compares through: the pinned hosts
# carry one stamp, and no pinned host still carries its own revision. A comparison
# that is silently not pinned reports a difference in every host, which reads like
# a fleet on fire rather than a broken comparison.
echo "6️⃣  Checking the revision stamp pin..."
if output=$(nix --extra-experimental-features nix-command --extra-experimental-features flakes eval --raw .#checks.x86_64-linux.revision-stamp.drvPath 2>&1); then
    echo "✅ Every pinned host carries the same revision stamp, and none keeps its own"
else
    echo "❌ Revision stamp check failed"
    report=$(printf '%s\n' "$output" | awk '/Revision stamp:/{seen=1} seen')
    printf '%s\n' "${report:-$(printf '%s\n' "$output" | tail -n 20)}"
    ERRORS=$((ERRORS + 1))
fi
echo ""

# 7. The hosts for CI to build: every NixOS host is there with its revision fixed,
# none needs llama-cpp's model files, llama-server's arguments reach it whole, and
# every host uses guild's cache.
echo "7️⃣  Checking the hosts for CI to build..."
if output=$(nix --extra-experimental-features nix-command --extra-experimental-features flakes eval --raw .#checks.x86_64-linux.ci-hosts.drvPath 2>&1); then
    echo "✅ ciHosts holds every host, with its revision fixed, without llama-cpp's model files and with llama-server's arguments quoted; every NixOS host is set up to use guild's cache"
else
    echo "❌ CI hosts check failed"
    report=$(printf '%s\n' "$output" | awk '/CI hosts:/{seen=1} seen')
    printf '%s\n' "${report:-$(printf '%s\n' "$output" | tail -n 20)}"
    ERRORS=$((ERRORS + 1))
fi
echo ""

# 8. SOPS secrets validation (check that *.sops.yaml files are SOPS-encrypted)
# Failures here are fatal: a *.sops.yaml missing its `sops:` block or `ENC[`
# values means plaintext credentials are about to be committed. An unreadable
# file is fatal too — the check could not be performed, which is not a pass.
echo "8️⃣  Validating SOPS secrets..."
SOPS_ERRORS=0
while IFS= read -r -d '' sops_file; do
  if [ ! -r "$sops_file" ]; then
    echo "❌ Cannot read SOPS file: $sops_file"
    SOPS_ERRORS=$((SOPS_ERRORS + 1))
    continue
  fi
  # A properly-encrypted SOPS YAML should contain:
  # - a top-level `sops:` metadata block, and
  # - at least one `ENC[` encrypted value somewhere
  if ! grep -qE '^sops:' "$sops_file" || ! grep -q 'ENC\[' "$sops_file"; then
    echo "❌ Unencrypted or malformed SOPS file: $sops_file"
    SOPS_ERRORS=$((SOPS_ERRORS + 1))
  fi
done < <(
  find . \
    -type f \
    -name "*.sops.yaml" \
    ! -name ".sops.yaml" \
    ! -path "*/.git/*" \
    -print0 2>/dev/null
)
if [ "$SOPS_ERRORS" -eq 0 ]; then
  echo "✅ SOPS secrets look encrypted"
else
  echo "❌ Found $SOPS_ERRORS unencrypted/malformed SOPS file(s)"
  ERRORS=$((ERRORS + SOPS_ERRORS))
fi
echo ""

# 9. Renovate's view of renovate.json: a rule the bot cannot read stops it opening
# pull requests for the whole repo, and only a bot issue days later says so. Runs
# the real Renovate, so it needs the network: that is why it is here and not in
# preflight, and not a flake check (a build sandbox has no network).
echo "9️⃣  Checking that Renovate can read its config..."
if ./scripts/verify-renovate.sh; then
  echo "✅ Renovate reads renovate.json without a config error, and the fixtures still prove both directions"
else
  echo "❌ Renovate config check failed"
  ERRORS=$((ERRORS + 1))
fi
echo ""

echo "🔟 Verifying flake.lock is unchanged..."
if git diff --name-only --exit-code flake.lock > /dev/null; then
  echo "✅ flake.lock unchanged"
else
  echo "❌ flake.lock changed during validation"
  git diff -- flake.lock
  ERRORS=$((ERRORS + 1))
fi
echo ""

# Summary
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
if [ $ERRORS -eq 0 ]; then
    echo "✅ All validation tests passed!"
    exit 0
else
    echo "❌ Validation failed with $ERRORS error(s)"
    exit 1
fi
