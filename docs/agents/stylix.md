# Stylix Theming

For Stylix settings or targets, and anything that could pull GUI packages into a server closure.

- Configured once at system level: `modules/nixos/_stylix.nix`, `modules/macos/_stylix.nix`. `homelab.stylix.*` reaches Home Manager via Stylix's `autoImport` + `followSystem`.
- HM-only target overrides (starship, waybar, zen-browser) are injected via `home-manager.sharedModules` in the system module.
- On by default everywhere; `homelab.stylix.enable = false` only as an explicit opt-out.
- Darwin Stylix has no `stylix.cursor`.

## Server closure hygiene

Servers disable the GTK, Qt, KDE, GNOME and `font-packages` targets (NixOS + HM), cursor theming, NixOS XDG sound/icon/mime assets, and HM `xdg.mime`; otherwise each server closure gains ~1 GB of Qt/GTK/Wayland/theme packages and 247 MiB of fonts. Gates: `_stylix.nix` (targets, XDG) and `home.nix` (HM `xdg.mime`). Dropping `font-packages` is safe: grub bakes its `.pf2` at build time (350 KiB, no runtime refs) and fontconfig only writes font *names*.
