# Zen Browser — privacy-focused Firefox fork with vertical tabs and workspaces.
# Profile config is split into a shared baseline (this module + its sub-modules)
# and machine-specific layouts that live in each machine's `_zen.nix`:
#
#   (shared)
#   settings.nix    — browser preferences
#   extensions.nix  — extensions and Zen Mods (common across all machines)
#   search.nix      — default + hidden search engines (Brave + built-in hides)
#
#   (per-machine, in machines/<host>/_zen.nix)
#   containers, spaces, pins — each host declares its own set directly
#   additional search.engines — usul adds the NixOS ecosystem engines
#
# NOTE: This module is imported unconditionally from programs/default.nix across
# all machines, but the `programs.zen-browser` option namespace only exists when
# the zen-browser flake HM module is loaded (desktops + macOS — see
# desktopNixOSModules and mkDarwinConfig in flake.nix). Every sub-module guards
# its config block with `lib.optionalAttrs (options.programs ? zen-browser)` to
# avoid "option does not exist" errors on servers. We use optionalAttrs rather
# than mkIf because mkIf still registers a conditional definition, which the
# module system rejects when the option namespace is entirely absent.
{
  lib,
  options,
  pkgs,
  homelabCfg,
  inputs,
  ...
}: {
  imports = [
    ./settings.nix
    ./extensions.nix
    ./search.nix
  ];

  # Guard: the zen-browser option namespace only exists when the flake's HM
  # module is loaded (desktops + macOS). Servers don't include it, so we must
  # not define programs.zen-browser at all — even a conditional mkIf definition
  # triggers "option does not exist". optionalAttrs returns {} at the Nix level
  # when the namespace is absent, preventing any definition from being registered.
  config = lib.optionalAttrs (options.programs ? zen-browser) {
    # Workaround for https://github.com/0xc000022070/zen-browser-flake/issues/63
    # MOZ_LEGACY_PROFILES=1 makes Zen skip per-installation profile pinning
    # (installs.ini) and use the default profile from profiles.ini, which is
    # the one Home Manager declares.  See the launchd block below for the
    # macOS-specific half of this workaround.
    home = {
      sessionVariables = {
        MOZ_LEGACY_PROFILES = "1";
      };
    };

    # macOS GUI apps inherit their environment from launchd, not the user's
    # shell, so home.sessionVariables alone does not reach Zen when launched
    # from Spotlight, Finder, or the Dock.  Register a LaunchAgent that runs
    # `launchctl setenv MOZ_LEGACY_PROFILES 1` at login so the variable is
    # exported into the GUI environment for every subsequently-spawned app.
    launchd = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
      agents = {
        moz-legacy-profiles = {
          inherit (homelabCfg.programs.zen) enable;
          config = {
            Label = "org.nix-community.home.moz-legacy-profiles";
            ProgramArguments = ["/bin/launchctl" "setenv" "MOZ_LEGACY_PROFILES" "1"];
            RunAtLoad = true;
          };
        };
      };
    };

    programs = {
      zen-browser = {
        inherit (homelabCfg.programs.zen) enable;
        setAsDefaultBrowser = true;
        languagePacks = ["en-US"];

        # Policies (Firefox-compatible enterprise policies)
        policies = {
          DisableTelemetry = true;
          DisableFirefoxStudies = true;
          DisablePocket = true;
          DisableFirefoxAccounts = true;
          DisableFormHistory = true;
          DisplayBookmarksToolbar = "newtab";
          OfferToSaveLogins = false;
          PasswordManagerEnabled = false;

          # Security — Disable autofill for sensitive data
          AutofillAddressEnabled = false;
          AutofillCreditCardEnabled = false;

          # UX — Disable update prompts and default browser checks
          DisableAppUpdate = true;
          DisableFeedbackCommands = true;
          DontCheckDefaultBrowser = true;

          # Privacy — Tracking protection
          EnableTrackingProtection = {
            Value = true;
            Locked = true;
            Cryptomining = true;
            Fingerprinting = true;
            EmailTracking = true;
          };

          # Privacy — Clear data on browser shutdown
          SanitizeOnShutdown = {
            FormData = true;
            Cache = true;
          };

          # DNS over HTTPS — disabled, using system DNS
          DNSOverHTTPS = {
            Enabled = false;
            ProviderURL = "https://private.canadianshield.cira.ca/dns-query";
            Locked = false;
          };
        };

        profiles = {
          default = {
            id = 0;
            isDefault = true;

            # Betterfox — curated Firefox performance, privacy, and UX tweaks.
            # Overrides for conflicts are in settings.nix.
            extraConfig = ''
              ${builtins.readFile "${inputs.betterfox}/Fastfox.js"}
              ${builtins.readFile "${inputs.betterfox}/Securefox.js"}
              ${builtins.readFile "${inputs.betterfox}/Peskyfox.js"}
            '';
          };
        };
      };
    };
  };
}
