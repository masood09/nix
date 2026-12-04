# Known Technical Debt

Workarounds in place and what must happen before each can go. The Tech debt entry under Task Docs in `AGENTS.md` says what belongs here.

- OpenCloud pinned to 4.0.8: a tested 7.x upgrade crash-looped NATS/JetStream on the existing on-disk state. Test migration on a non-production instance before changing the image.
- Collabora pinned to 26.04.2.1.1: the custom entrypoint needs `/bin/bash`, which newer images dropped. Replace the shell-dependent wrapper before upgrading.
- The Arr module has temporary nixflix workarounds for Prowlarr host validation/readiness and Seerr's Jellyfin URL. Remove when nixflix supports the current APIs.
- nixflix notification provisioning fails when Sonarr/Radarr/Lidarr reject an existing notification update with HTTP 400. Keep the notification-reset workaround until the updater reports API response bodies and handles schema changes.
- nixflix's slskd module sets `users.groups.media = mkForce {}`, dropping the gid, so the Arr module forces gid 169 back. Remove when upstream stops emptying the group; recheck on every nixflix bump, since the condition can't detect whether the wipe still exists. The media assertions beside it catch only a changed gid or a dropped `mediaUsers` entry.
- From `nixpkgs-unstable` because stable lags or breaks: Actual Budget, Immich, Karakeep, Lidarr, Open WebUI, Seerr, llama.cpp, SearXNG, MCP servers mcp-grafana, ha-mcp and mcp-searxng, and Attic (stable's is from September 2025). Open WebUI targets 0.13.x (stable 0.12.5) and is the first non-free package in a service closure (`allowUnfree`). Lidarr needs 3.1.6+ for nixflix's delay-profile API (stable 3.1.0). mcp-grafana (read-only Grafana MCP on mentat, behind LiteLLM) needs 2.x for file-based tokens and query guardrails (stable 0.14.0). ha-mcp needs 9.x for `/readonly` (stable 7.x); stable has no mcp-searxng. SearXNG's scraped engines keep changing and blocking, and stable's May 2026 snapshot hit CAPTCHAs on first searches. Re-test and drop each override when stable catches up.
- heartbeat pins `homelab.services.aurral.package = pkgs.aurral_213` so Aurral 2.13 can migrate the 2.10 database before nixpkgs 26.11's Aurral 3. Drop the override once the fleet runs Aurral 3.
- `work-okta` can't use several third-party Homebrew taps (corporate Artifactory). Treat those casks/brews as blocked fallbacks; periodically re-check nixpkgs/HM and Artifactory.
- Fingerprint login doesn't unlock GNOME Keyring; password login is the workaround on affected desktops.
- Zen sets `MOZ_LEGACY_PROFILES=1` to work around upstream profile pinning. Re-evaluate once upstream fixes it.
- Custom packages with hand-maintained versions (e.g. `cgm-remote-monitor`) need an explicit release-tracking decision before counting as automated.
- ixian replaces the shared htpc zen kernel with LTS: linux-zen 7.3.4 panics at boot on its board. Drop when a fixed 7.3.x zen lands (`machines/ixian/hardware-configuration.nix`).
- ixian has Strata auto-update off, engine and Control pinned by hand on the host: newer Control rejects the `-uncensored` model names model-router forwards unchanged. Re-enable once model-router rewrites `model` to the name Strata serves (`machines/ixian/_config.nix`).
- ixian builds `dwarfs` with tests off; some fail at the pinned revision. Re-test with checks on once upstream or the pinned libarchive fixes it (`machines/ixian/_gamectl.nix`).
- model-router builds with Go 1.27: stable's default Go (1.26.10) lacks the GO-2026-6859 fix (in 1.26.11 and 1.27). Return to the default Go, in the `model-router` repo, once stable's default has it.
- nixflix's `mkForce` drops the uid pins for qbittorrent, slskd and navidrome, so each host picks a runtime uid that a rebuild from backup won't restore. The Registry records all three as dropped-pin named exceptions. Remove once the uids are pinned again, upstream or by renumbering into the service Block (issue #161).
- `just lint` ignores three `actionlint` messages about runner images and the GitHub App token action, whose built-in lists are behind GitHub's. Remove each from `.github/actionlint.yaml` once an update accepts it.
