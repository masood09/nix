# Homelab program options — central registry of homelab.programs.* enable flags.
# Each program module reads its flag from here to decide whether to activate.
# Programs default to true (always-on) or false (opt-in) depending on how
# commonly they're used across machines.
{
  config,
  lib,
  ...
}: let
  # Ports and service ids are allocated by the fleet table. (docs/adr/0001)
  lokiSlot = config.homelab.registry.services.loki;
  aiToolsCfg = config.homelab.programs.ai_tools;
  aiToolsEnabled = aiToolsCfg.enable;
  # Keep the existing per-tool flags as the module activation point so the
  # concrete Home Manager program modules stay small and machine configs can
  # move to a single AI registry without changing their internals.
  hasAiTool = tool: aiToolsEnabled && lib.elem tool aiToolsCfg.tools;
in {
  options = {
    homelab = {
      programs = {
        agent-skills = {
          enable = lib.mkEnableOption "Matt Pocock's agent skills for Pi.";

          categories = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = ["engineering" "productivity"];
            example = ["engineering"];
            description = ''
              Buckets of github:mattpocock/skills to install. `misc` is frozen
              and unmaintained upstream and holds Claude-Code-only hooks,
              `in-progress` and `deprecated` are excluded by default.
            '';
          };

          overrides = lib.mkOption {
            type = lib.types.attrsOf lib.types.path;
            default = {};
            example = {grilling = ./agent-skills/grilling;};
            description = ''
              Skill directories from this repo, keyed by skill name, that
              shadow the read-only upstream copy. Upstream takes no pull
              requests, so any local change to a skill belongs here.
            '';
          };
        };

        ai_tools = {
          enable = lib.mkEnableOption "Whether to enable AI tooling selection.";

          tools = lib.mkOption {
            type = lib.types.listOf (
              lib.types.enum [
                "claude-code"
                "codex"
                "opencode"
                "pi"
                "qwen-code"
              ]
            );
            default = [];
            description = ''
              AI coding tools to install on this machine. Values are validated
              against a fixed enum so only supported tool modules can be
              selected.
            '';
          };
        };

        bat = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable bat.
            '';
          };
        };

        btop = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable btop.
            '';
          };
        };

        claude-code = {
          enable = lib.mkEnableOption "Whether to enable Claude Code.";
        };

        codex-cli = {
          enable = lib.mkEnableOption "Whether to enable Codex CLI.";

          trustedProjects = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [];
            example = ["/home/masoodahmed/code/work"];
            description = ''
              Absolute paths Codex should treat as trusted workspaces.

              These paths are merged into Codex's writable config.toml on
              activation. Codex can also remember additional trusted paths
              interactively; those are preserved across rebuilds.
            '';
          };
        };

        direnv = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable direnv.
            '';
          };
        };

        element-desktop = {
          enable = lib.mkEnableOption "Whether to enable Element Desktop.";

          baseUrl = lib.mkOption {
            type = lib.types.str;
            default = "https://chat.mantannest.com";
            description = "Default Matrix homeserver base URL for Element Desktop.";
          };

          serverName = lib.mkOption {
            type = lib.types.str;
            default = "chat.mantannest.com";
            description = "Default Matrix server name for Element Desktop.";
          };
        };

        emacs = {
          enable = lib.mkEnableOption "Whether to enable emacs.";
        };

        eza = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable eza.
            '';
          };
        };

        fastfetch = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable fastfetch.
            '';
          };

          showOnLogin = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to show fastfetch on interactive shell login.
            '';
          };

          zpools = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [];
            description = "ZFS pool names to show usage for in fastfetch output.";
          };

          zshInitOrder = lib.mkOption {
            type = lib.types.int;
            default = 650;
            description = "Order value for fastfetch in zsh initialization (lower runs earlier).";
          };
        };

        fd = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable fd.
            '';
          };
        };

        fish = {
          enable = lib.mkEnableOption "Whether to enable fish shell.";
        };

        fzf = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable fzf.
            '';
          };
        };

        gh = {
          enable = lib.mkEnableOption "Whether to enable the GitHub CLI (gh).";
        };

        git = {
          enable = lib.mkEnableOption "Whether to enable git.";

          userName = lib.mkOption {
            default = "Masood Ahmed";
            type = lib.types.str;
            description = ''
              The userName option for git.
            '';
          };

          userEmail = lib.mkOption {
            default = "me@ahmedmasood.com";
            type = lib.types.str;
            description = ''
              The userEmail option for git.
            '';
          };

          githubUsername = lib.mkOption {
            default = "masood09";
            type = lib.types.str;
            description = "GitHub username used for git configuration.";
          };

          signing = {
            method = lib.mkOption {
              type = lib.types.enum [
                "ssh"
                "gpg"
              ];
              default = "ssh";
              description = "Git commit signing method. 'ssh' (default) or 'gpg' (OpenPGP).";
            };

            gpgKey = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "GPG key id or fingerprint to use when signing.method = 'gpg'.";
            };

            sshKeyFile = lib.mkOption {
              type = lib.types.nullOr lib.types.path;
              default = null;
              description = "SSH public key file to use when signing.method = 'ssh'. Defaults to ~/.ssh/id_ed25519.pub if null.";
            };
          };
        };

        gpg = {
          enable = lib.mkEnableOption "Whether to enable GPG.";
        };

        kitty = {
          enable = lib.mkEnableOption "Whether to enable kitty terminal.";
        };

        litellm-mcp = {
          enable = lib.mkEnableOption "Claude Code and OpenCode using the MCP servers of LiteLLM's MCP gateway";

          host = lib.mkOption {
            type = lib.types.str;
            default = "mentat";
            description = ''
              NixOS configuration running the LiteLLM gateway. Its
              homelab.services.litellm.webDomain gives the /mcp URL.
            '';
          };

          bundles = lib.mkOption {
            type = lib.types.nullOr (lib.types.listOf lib.types.str);
            default = null;
            example = ["observability" "nix" "search"];
            description = ''
              MCP bundles to offer as separate client connections, named as in
              the gateway host's homelab.mcp.bundles (machines/mentat/_mcp.nix).
              Each becomes its own MCP connection at
              https://<webDomain>/mcp/<servers>, which the client can connect to
              or disconnect from on its own; the key still decides which of them
              it may reach. Null offers every bundle the gateway defines. An
              unknown name is a build error.
            '';
          };

          claudeCodeKeyFile = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = lib.literalExpression ''config.sops.secrets."litellm/claude-code-key".path'';
            description = ''
              File holding Claude Code's LiteLLM virtual key, readable by the
              user. Its MCP grants decide which servers Claude Code reaches;
              it should allow no model beyond a harmless one. Null leaves
              Claude Code out. OpenCode uses its own gateway key,
              programs.opencode.litellm.apiKeyFile.
            '';
          };
        };

        logcli = {
          enable = lib.mkEnableOption "Whether to enable logcli (Loki CLI).";

          remoteHost = lib.mkOption {
            type = lib.types.str;
            default = "heartbeat";
            description = ''
              SSH host running Loki. logcli reaches it through an SSH local
              port forward because Loki binds to loopback only.
            '';
          };

          remotePort = lib.mkOption {
            type = lib.types.port;
            default = lokiSlot.listen.port;
            description = "Port Loki listens on at the remote end of the tunnel.";
          };

          localPort = lib.mkOption {
            type = lib.types.port;
            default = lokiSlot.listen.port;
            description = "Local port the SSH forward binds to.";
          };
        };

        neovim = {
          enable = lib.mkEnableOption "Whether to enable neovim.";
        };

        oci-cli = {
          enable = lib.mkEnableOption "Whether to enable Oracle Cloud CLI.";
        };

        hermes-desktop = {
          enable = lib.mkEnableOption "Whether to enable the Hermes Agent desktop app.";
        };

        opencode = {
          enable = lib.mkEnableOption "Whether to enable opencode.";

          litellm = {
            host = lib.mkOption {
              type = lib.types.str;
              default = "mentat";
              description = ''
                NixOS configuration running the LiteLLM gateway. OpenCode's
                model list is generated from its homelab.services.litellm
                catalog, so it never needs editing here.
              '';
            };

            minContextLength = lib.mkOption {
              type = lib.types.ints.positive;
              default = 65536;
              description = ''
                Only models whose backend has at least this context are listed.
                OpenCode's agent prompt alone is ~12K tokens and sessions grow
                far past that, so short-context engines (heartbeat's 32K Gemma,
                which also needs ~2 minutes for that prompt) are left out.
              '';
            };

            maxContextLength = lib.mkOption {
              type = lib.types.nullOr lib.types.ints.positive;
              default = null;
              example = 131072;
              description = ''
                Upper bound on the context OpenCode is told each model has; a
                model lists the smaller of this and its backend's context. It
                only changes when OpenCode compacts a session (the backend
                still serves its full context), so long sessions stay faster
                and cheaper to prefill. Null uses the backend's context.
              '';
            };

            apiKeyFile = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              example = lib.literalExpression ''config.sops.secrets."litellm/opencode-key".path'';
              description = ''
                File holding OpenCode's LiteLLM virtual key, readable by the
                user. OpenCode reads it at start ({file:} substitution), so the
                key never enters the Nix store. Null leaves the gateway out.
              '';
            };
          };
        };

        opentofu = {
          enable = lib.mkEnableOption "Whether to enable OpenTofu.";
        };

        pi = {
          enable = lib.mkEnableOption "Whether to enable the pi coding agent.";

          litellm = {
            host = lib.mkOption {
              type = lib.types.str;
              default = "mentat";
              description = ''
                NixOS configuration running the LiteLLM gateway. Pi's model
                list is generated from its homelab.services.litellm catalog,
                so it never needs editing here.
              '';
            };

            minContextLength = lib.mkOption {
              type = lib.types.ints.positive;
              default = 65536;
              description = ''
                Only models whose backend has at least this context are listed.
                Pi's agent prompt is far smaller than OpenCode's, but sessions
                still grow well past heartbeat's short-context engines, and
                those are the fleet's slowest, so they are left out by default.
              '';
            };

            maxContextLength = lib.mkOption {
              type = lib.types.nullOr lib.types.ints.positive;
              default = null;
              example = 131072;
              description = ''
                Upper bound on the context Pi is told each model has; a model
                gets the smaller of this and its backend's context. Pi
                compacts sessions against it, so long sessions stay faster and
                cheaper to prefill. Null uses the backend's context.
              '';
            };

            apiKeyFile = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              example = lib.literalExpression ''config.sops.secrets."litellm/pi-key".path'';
              description = ''
                File holding Pi's LiteLLM virtual key, readable by the user.
                Pi's models.json and mcp.json reference it as a "!cat" command
                evaluated at request time, so the key never enters the Nix
                store. Null leaves the gateway out.
              '';
            };
          };

          themes = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = ["gruvbox-dark"];
            example = ["gruvbox-dark" "tokyo-night"];
            description = ''
              Theme names from pkgs.oh-pi-themes to install into
              ~/.pi/agent/themes. Names must match a theme file in that
              package (themes/<name>.json), and Pi requires the file name to
              match the theme's own name field.

              This directory is the only place Pi hot-reloads a theme from, so
              the files are linked here rather than referenced through the
              themes setting. Installing a theme does not select it: the
              selection is the theme key in ~/.pi/agent/settings.json, which
              this module leaves to Pi (/settings -> Theme).
            '';
          };
        };

        prism-launcher = {
          enable = lib.mkEnableOption "Whether to enable Prism Launcher.";
        };

        qwen-code = {
          enable = lib.mkEnableOption "Whether to enable Qwen Code.";
        };

        ripgrep = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable ripgrep.
            '';
          };
        };

        starship = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable starship prompt.
            '';
          };
        };

        tmux = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable tmux.
            '';
          };
        };

        vesktop = {
          enable = lib.mkEnableOption "Whether to enable the Vesktop (Discord) desktop client.";
        };

        zen = {
          enable = lib.mkEnableOption "Whether to enable Zen browser.";
        };

        zoxide = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable zoxide.
            '';
          };
        };

        zsh = {
          enable = lib.mkOption {
            default = true;
            type = lib.types.bool;
            description = ''
              Whether to enable zsh.
            '';
          };
        };
      };
    };
  };

  config = {
    homelab = {
      programs = {
        # `mkDefault` keeps the new aggregate selector as the preferred machine
        # interface while still allowing an explicit per-tool override if a
        # machine ever needs to diverge temporarily.
        # Skills follow Pi for now: _agent-skills.nix only writes Pi's skill
        # directory, so the skills arrive exactly where Pi does.
        agent-skills = {
          enable = lib.mkDefault (hasAiTool "pi");
        };

        claude-code = {
          enable = lib.mkDefault (hasAiTool "claude-code");
        };

        codex-cli = {
          enable = lib.mkDefault (hasAiTool "codex");
        };

        opencode = {
          enable = lib.mkDefault (hasAiTool "opencode");
        };

        pi = {
          enable = lib.mkDefault (hasAiTool "pi");
        };

        qwen-code = {
          enable = lib.mkDefault (hasAiTool "qwen-code");
        };
      };
    };
  };
}
