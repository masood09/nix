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

# Pre-flight checks — run before deploy to catch formatting and lint errors early
preflight:
    @echo "Running pre-flight checks..."
    @{{ nix }} fmt -- --check .
    @just lint

# Full validation — every host eval, sops, lock drift (slower than preflight)
test:
    ./test-flake.sh

up:
    {{ nix }} flake update

lint:
    statix check .

fmt:
    {{ nix }} fmt .

# Regenerate the tables in docs/service-registry.org from the allocation table
# (modules/shared/registry.nix). Explicit on purpose: evaluating a host never writes
# the document, and `just test` fails naming the disagreeing rows when the committed
# copy has drifted from the table.
registry:
    ./scripts/registry-docs.sh render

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
