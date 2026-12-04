# Homelab options — ThinkPad T14 Gen 3 laptop with Niri desktop, bluetooth, gaming.
{config, ...}: {
  config = {
    # thinkpad_acpi ships with the volume/mute/brightness/kbd-backlight hotkey
    # bits (20-22, 15-17) disabled by default, so Fn+F1-F4 never reach evdev
    # even though niri's XF86Audio* binds are correct. hotkey_mask resets on
    # every boot, so re-enable it (to hotkey_all_mask, measured via
    # /sys/devices/platform/thinkpad_acpi/hotkey_all_mask) each time the
    # device appears.
    services = {
      chrony = {
        # Chrony handles NetworkManager-managed laptop connectivity and resume
        # more reliably than systemd-timesyncd.
        enable = true;
        servers = [
          "0.nixos.pool.ntp.org"
          "1.nixos.pool.ntp.org"
          "2.nixos.pool.ntp.org"
          "3.nixos.pool.ntp.org"
        ];
      };

      udev = {
        extraRules = ''
          SUBSYSTEM=="platform", KERNEL=="thinkpad_acpi", ATTR{hotkey_mask}="0xfffffffb"
        '';
      };
    };

    homelab = {
      role = "desktop";
      purpose = "Primary Laptop (NixOS Desktop)";

      guildCache = {
        enable = true;
      };
      isRootZFS = false;
      isEncryptedRoot = true;
      impermanence = true;

      networking = {
        hostName = "usul";
        wireless_enable = true;
      };

      services = {
        # This laptop is off-tailnet on the home LAN, so once the monitoring
        # backend moves to watchfulsystem (OCI, tailnet-only ingest) it can't
        # reach it. Stop shipping telemetry rather than buffering to nowhere.
        alloy = {
          enable = false;
        };
      };

      desktop = {
        enable = true;

        # Steam, Gamescope, GameMode, Proton-GE, MangoHud. GameMode applies
        # AMD GPU DPM tuning on this machine (see _gaming.nix).
        gaming = {
          enable = true;
        };

        niri = {
          enable = true;
        };
      };

      hardware = {
        audio = {
          enable = true;
        };

        bluetooth = {
          enable = true;
        };

        # Leave fingerprint support off on usul. Shared desktop modules gate
        # fprintd and PAM fingerprint auth on this flag, so disabling it keeps
        # the machine on the password-only path. Bitwarden system-auth unlock is
        # no longer tied to this flag — see programs.bitwarden below.
        fingerprint = {
          enable = false;
        };

        graphics = {
          enable = true;

          driver = "amd";
        };
      };

      stylix = {
        wallpaper = ../../nix/wallpapers/cosy-retreat-sunset.png;
      };

      programs = {
        # Central AI registry: the listed tools are installed locally, each via
        # its own homelab.programs.<tool> flag.
        ai_tools = {
          enable = true;
          tools = [
            "claude-code"
            "codex"
            "opencode"
            "pi"
            "qwen-code"
          ];
        };
        # OpenCode talks to the LiteLLM gateway with its own virtual key; its
        # model list is generated from the gateway's catalog.
        opencode = {
          litellm = {
            apiKeyFile = config.sops.secrets."litellm/opencode-key".path;
            # 128K: Strata serves 256K, but on ixian a long session's prefill
            # gets slow well before that, so OpenCode compacts at 128K.
            maxContextLength = 131072;
          };
        };
        # Pi gets the same gateway treatment: catalog-generated models.json
        # with its own virtual key, compacting at the same 128K cap.
        pi = {
          litellm = {
            apiKeyFile = config.sops.secrets."litellm/pi-key".path;
            maxContextLength = 131072;
          };
        };
        # Claude Code, OpenCode and Pi use the MCP servers behind LiteLLM
        # (fleet logs, metrics and alerts from Grafana, Nix option lookup, Home
        # Assistant, GitHub, web search), each client with its own LiteLLM key.
        # One connection per bundle, so a client connects to the servers it
        # wants; bundles are defined on the gateway (machines/mentat/_mcp.nix)
        # and selected here, e.g. bundles = ["grafana" "nixos"]. Null (here)
        # offers all of them.
        litellm-mcp = {
          enable = true;
          claudeCodeKeyFile = config.sops.secrets."litellm/claude-code-key".path;
        };
        # Bitwarden system-auth unlock: install the polkit action and grant it
        # silently for the active session so the vault auto-unlocks at launch.
        # Safe here because usul autologins from the boot password and the login
        # keyring is already unlocked by pam_fde_boot_pw.
        bitwarden = {
          systemAuthUnlock = {
            enable = true;
            passwordless = true;
          };
        };
        element-desktop = {
          enable = true;
        };
        vesktop = {
          enable = true;
        };
        emacs = {
          enable = true;
        };
        fish = {
          enable = true;
        };
        gh = {
          enable = true;
        };
        # Hermes Agent desktop client, from llm-agents (built on nixpkgs-unstable).
        hermes-desktop = {
          enable = true;
        };
        git = {
          enable = true;
        };
        kitty = {
          enable = true;
        };
        # Queries the fleet's Loki on heartbeat over an SSH port forward.
        logcli = {
          enable = true;
        };
        neovim = {
          enable = true;
        };
        oci-cli = {
          enable = true;
        };
        opentofu = {
          enable = true;
        };
        prism-launcher = {
          enable = true;
        };

        zen = {
          enable = true;
        };
      };
    };
  };
}
