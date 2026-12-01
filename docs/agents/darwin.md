# Darwin And Homebrew

`AGENTS.md` points here before adding a package to `work-okta` or reaching for a Homebrew cask, brew or tap.

The long-term direction on `work-okta` is to phase out Homebrew casks and `masApps` in favor of nixpkgs / Home Manager. Homebrew is a fallback for packages that don't yet build cleanly on Darwin via nixpkgs. The corporate Artifactory proxy blocks all third-party taps, so shared taps/brews/casks are force-cleared in `machines/work-okta/_packages.nix`.

- New Darwin packages default to nixpkgs/HM; fall back to Homebrew only for a concrete blocker.
- A fallback cask carries a `TECH DEBT:` comment next to it naming the blocker, and is re-evaluated periodically.
- When a Darwin build breaks and the easy fix is "just use the cask," frame it as tech debt, not the preferred solution.
- `work-okta` has no `_config.nix`; its `homelab.*` options live in `default.nix`.
- `just test` does not evaluate Darwin. Evaluate it directly: `nix eval .#darwinConfigurations.work-okta.system.primaryUser`, or build `.#darwinConfigurations.work-okta.system`.
