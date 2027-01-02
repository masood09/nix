default:
    just --list

user := 'masoodahmed'
# Override on CLI to deploy remotely: just machine=heartbeat deploy
machine := ''
# Remote hosts whose sudo needs a password (htpc/desktop role without a
# passwordless override): nixos-rebuild prompts once for it up front.
askSudo := if machine == "ixian" { "--ask-sudo-password" } else { "" }
# Wrapper that enables experimental features regardless of system nix.conf
# (some Determinate-based Darwin installs don't have them on by default)
nix := "nix --extra-experimental-features 'nix-command flakes'"
# This machine's Nix system, for picking a flake check to build.
system := arch() + "-" + if os() == "macos" { "darwin" } else { os() }

# Build and activate the system configuration.
# Local: rebuilds the current machine (Darwin or NixOS).
# Remote: builds on and deploys to the target machine via SSH.
deploy: preflight
    @if [ "$(uname)" = "Darwin" ] && [ -z "{{ machine }}" ]; then \
      sudo darwin-rebuild switch --flake .; \
    elif [ -z "{{ machine }}" ]; then \
      nixos-rebuild switch --sudo --flake .; \
    else \
      nixos-rebuild switch --no-reexec --flake ".#{{ machine }}" --sudo {{ askSudo }} --target-host "{{ user }}@{{ machine }}" --build-host "{{ user }}@{{ machine }}"; \
    fi

# Pre-flight checks — run before deploy to catch formatting, lint and Registry
# errors (tests, table check, stale listing) early
preflight:
    @echo "Running pre-flight checks..."
    @{{ nix }} fmt -- --check .
    @just lint
    @./scripts/verify-privacy.sh
    @{{ nix }} build --no-link '.#checks.{{ system }}.registry-table'

# What each tracked hook checks, and how to bypass one, is written in the hook
# itself and in AGENTS.md. A clone carries these files but not the
# core.hooksPath setting, so run this once per clone: it points core.hooksPath
# at git-hooks/.
hooks:
    git config core.hooksPath git-hooks

# Regenerate docs/service-registry.org from lib/registry.nix. The temp file keeps
# the old listing in place if evaluation fails.
registry:
    @tmp=$(mktemp) && {{ nix }} eval --raw '.#lib.registryListing' > "$tmp" && cat "$tmp" > docs/service-registry.org; status=$?; rm -f "$tmp"; exit $status

# Full validation — the sim mode tests first, then every NixOS host to its
# toplevel, Registry coverage, sops, Renovate's reading of its config (needs the
# network), lock drift (minutes)
test: test-sim
    ./test-flake.sh

# ixian's sim mode without hardware: the wheel and controller listeners with
# fake input events, and the console-mode controller script under a simulated
# clock (builds that one unit; skips itself where user namespaces are off)
test-sim:
    ./scripts/tests/ixian-sim/run.sh
    ./scripts/tests/console-mode/run.sh

# Start services in VMs and use them. x86_64 Linux with KVM only, and too slow for
# preflight.
vm-test:
    {{ nix }} build --no-link --print-build-logs '.#checks.x86_64-linux.attic'

# Show how CI is going: `just ci`, or `just ci main` for another branch, or a run's ID
ci run='':
    @./scripts/ci-status.sh {{ run }}

up:
    {{ nix }} flake update

# Compare one NixOS host against a revision: its collected ports, uids and gids,
# and its whole system derivation with the revision stamp pinned on both sides
eval-diff host base='main':
    ./eval-diff.sh {{ host }} {{ base }}

lint:
    statix check .
    {{ nix }} run --inputs-from . nixpkgs#actionlint

fmt:
    {{ nix }} fmt .

gc age='7d':
    sudo nix-collect-garbage --delete-older-than {{ age }} && nix-collect-garbage --delete-older-than {{ age }}

repair:
    sudo nix-store --verify --check-contents --repair

sops-rotate:
    @if git diff --name-only -- '*.sops.yaml' | grep -q .; then \
      echo "ERROR: uncommitted changes in sops files — commit or stash first"; \
      git diff --name-only -- '*.sops.yaml'; \
      exit 1; \
    fi
    find . -name "*.sops.yaml" -type f ! -name ".sops.yaml" -print0 | xargs -0 -n1 sops --rotate --in-place

sops-update:
    find . -name "*.sops.yaml" -type f ! -name ".sops.yaml" -exec sops updatekeys {} \;

build-iso:
    {{ nix }} build .#nixosConfigurations.nixiso.config.system.build.isoImage
