# CI And The Binary Cache

What you can't see from the workflows and modules.

- **Uploads run only on `main`**, and so do their secrets. Before merging a change to those steps, take them out of `ci.yml` and run them in a NixOS VM test, with a real Headscale if they join the tailnet.
- **Headscale's policy** decides what runners can reach. It lives in Headscale's database on meshcontrol, not in the repo: read it with `sudo headscale policy get`, and test a new one with `sudo headscale policy check -f <file>`. Changing the live policy needs the user's approval. The rules for CI are in `docs/secrets-rotation.org`, with the yearly keys.
- **A new cache has a new public key**, which is in three places: `modules/nixos/_guild-cache.nix`, `lib/ci-hosts-check.nix` and `.github/workflows/ci.yml`.
