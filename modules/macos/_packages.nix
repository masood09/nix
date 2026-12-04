# macOS packages — Homebrew casks for GUI apps and taps for formulae
# not available in nixpkgs (Aerospace, SketchyBar, Kanata, etc.).
# `cleanup = "zap"` removes apps not listed here on activation.
{
  config,
  pkgs,
  inputs,
  ...
}: let
  homelabCfg = config.homelab;
in {
  environment = {
    systemPackages = with pkgs; [
      # Zen browser now managed via home-manager module
    ];
  };

  nix-homebrew = {
    enable = true;
    user = homelabCfg.primaryUser.userName;
    mutableTaps = true;
  };

  homebrew = {
    enable = true;
    global = {
      autoUpdate = true;
    };
    onActivation = {
      autoUpdate = false;
      upgrade = false;
      cleanup = "zap";
    };
    brews = [
      "borders"
      "sketchybar"
      "kanata"
    ];
    # Homebrew 6.0 turns on HOMEBREW_REQUIRE_TAP_TRUST, so `brew bundle` refuses
    # formulae and casks from a tap that its Brewfile entry doesn't trust — and a
    # plain-name entry (e.g. the `sketchybar` brew below) takes its trust from the
    # tap that provides it. Official taps are always trusted.
    taps = [
      {
        name = "d12frosted/emacs-plus";
        trusted = true;
      }
      {
        name = "FelixKratz/formulae";
        trusted = true;
      }
      {
        name = "nikitabobko/tap";
        trusted = true;
      }
    ];
    casks = [
      "nikitabobko/tap/aerospace"
      "alfred"
      "appcleaner"
      "emacs-plus-app"
      "karabiner-elements"
      "shortcat"
      "tailscale-app"
      # Zen browser now installed via Nix (see systemPackages above)
    ];
    masApps = {
      "Amphetamine" = 937984704;
      "Unarchiver" = 425424353;
    };
  };
}
