# User packages — role-based package lists for servers, desktops, and macOS.
# Tool-specific packages (emacs, oci-cli, etc.) live in their own _<name>.nix
# modules; this file covers shared dev CLIs and platform-specific packages.
{
  homelabCfg,
  inputs,
  lib,
  pkgs,
  ...
}: let
  inherit (homelabCfg) role;

  globalPkgs = with pkgs; [
    # Packages installed on every machine
  ];
in {
  home = {
    packages =
      globalPkgs
      ++ lib.optionals (role == "server") (with pkgs; [
        # Server-only packages
      ])
      ++ lib.optionals (role == "desktop") (with pkgs; [
        # Dev tools and CLIs (shared across Linux and macOS desktops)
        age
        alejandra
        findutils
        go
        just
        jq
        sops
        statix
        stow
      ])
      # Tools coding agents reach for. Anything rarer they get through
      # `nix shell` instead (see the instructions in _pi.nix).
      ++ lib.optionals homelabCfg.programs.ai_tools.enable (with pkgs; [
        deadnix
        dnsutils # dig
        file
        lsof
        nix-diff
        nvd
        (python3.withPackages (ps: [ps.pyyaml ps.requests]))
        shfmt
        sqlite
        tree
        yq-go
      ])
      ++ lib.optionals (role == "desktop" && pkgs.stdenv.hostPlatform.isLinux) (with pkgs; [
        # Linux-only desktop GUI apps. Keep user-facing applications here so
        # they follow the desktop role rather than individual machine configs.
        # Bitwarden's matching system-auth policy still lives in the NixOS
        # desktop module because polkit actions are system-wide state. Element
        # Desktop is managed via Home Manager's native module in
        # `_element-desktop.nix` so it can carry package overrides/settings.
        bitwarden-desktop
        file-roller # graphical archive manager
        jellyfin-media-player # Jellyfin desktop client for self-hosted media
        lutris # Wine game manager
        p7zip # 7z compression and extraction
        stremio-linux-shell # Stremio desktop client; avoids the removed Qt5 package
        unar # RAR and other archive extraction, including RAR5
        unzip
        winetricks # Windows runtime/component installer for Wine prefixes
        cabextract # Winetricks helper for cabinet installers
        zip
      ])
      # macOS-specific (coreutils for GNU compat, nixos-rebuild for remote deploys)
      ++ lib.optionals (role == "desktop" && pkgs.stdenv.hostPlatform.isDarwin) (with pkgs; [
        coreutils
        coreutils-prefixed
        fontconfig # fc-list/fc-cache for Doom Emacs font discovery (doom doctor)
        nixos-rebuild

        # Fonts (on NixOS these are installed system-wide via fonts.packages)
        # Sans-serif / serif
        dejavu_fonts
        noto-fonts
        noto-fonts-cjk-sans
        # Emoji
        noto-fonts-color-emoji
      ]);
  };
}
