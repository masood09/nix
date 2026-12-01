# Darwin And Homebrew

For packages on `work-okta` and any Homebrew cask, brew or tap.

Direction: phase out Homebrew casks and `masApps` for nixpkgs / Home Manager. Homebrew is a fallback for packages that don't build cleanly on Darwin. Corporate Artifactory blocks all third-party taps, so shared taps/brews/casks are force-cleared in `machines/work-okta/_packages.nix`.

- New packages come from nixpkgs/HM; Homebrew only for a concrete blocker.
- A fallback cask gets a `TECH DEBT:` comment naming the blocker, and is re-checked periodically.
- When a Darwin build breaks and "just use the cask" is the easy fix, treat it as tech debt, not the answer.
- `work-okta` has no `_config.nix`; its `homelab.*` options are in `default.nix`.
- `just test` skips Darwin. Check directly: `nix eval .#darwinConfigurations.work-okta.system.primaryUser` or build `.#darwinConfigurations.work-okta.system`.
