# Stylix Theming

`AGENTS.md` points here before touching Stylix settings or targets, or anything that could pull GUI packages into a server closure.

- Single source of truth at system level: `modules/nixos/_stylix.nix` (NixOS), `modules/macos/_stylix.nix` (Darwin). All `homelab.stylix.*` settings propagate to Home Manager via Stylix's `autoImport` + `followSystem`.
- HM-only target overrides (starship, waybar, zen-browser) are injected via `home-manager.sharedModules` in the system module.
- Stylix is enabled by default on all machines; set `homelab.stylix.enable = false` only for an explicit opt-out.
- Darwin Stylix has no `stylix.cursor` (no cursor module in `darwinModules`).

## Server closure hygiene

Servers disable the GTK, Qt, KDE, GNOME, and `font-packages` Stylix targets (NixOS + HM), cursor theming, NixOS XDG sound/icon/mime assets, and HM `xdg.mime`. Without these gates every server closure pulls ~1 GB of Qt/GTK/Wayland/theme packages plus 247 MiB of fonts. The gates live in `_stylix.nix` (NixOS + HM targets, XDG) and `home.nix` (HM `xdg.mime`). Dropping `font-packages` is safe because the grub target bakes its `.pf2` at build time (350 KiB, no runtime refs) and the fontconfig target only writes font *names*.
