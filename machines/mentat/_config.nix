# Homelab options — secondary DNS (Blocky + Unbound) and the LiteLLM gateway.
{
  config,
  lib,
  ...
}: let
  table = import ../../lib/registry.nix;
in {
  config = {
    homelab = {
      purpose = "Secondary DNS (DNS Filtering) & LiteLLM gateway";

      guildCache = {
        enable = true;
      };
      isRootZFS = true;
      isEncryptedRoot = true;
      impermanence = true;

      networking = {
        hostName = "mentat";
      };

      programs = {
        fastfetch = {
          zpools = ["rpool"];
        };
      };

      services = {
        # The wildcard certificate Caddy serves llm.mantannest.com with.
        acme = {
          zfs = {
            enable = true;
          };
        };

        # Disabled: Blocky's config is fully declarative, tailscale's node
        # state is re-creatable, and LiteLLM's state lives in heartbeat's
        # Postgres (backed up there). Enable (with restic secrets) if mentat
        # ever holds state of its own.
        backup = {
          enable = false;
        };

        # Same setup as caretaker (primary): listen on :53, Unbound upstream.
        blocky = {
          enable = true;
        };

        caddy = {
          enable = true;
        };

        # Gateway for ixian (heavy) and heartbeat (light, 24/7), reached over
        # the tailnet with the shared backend key. ixian is reached through
        # the local wake proxy (_wol.nix): if ixian has suspended itself, a
        # heavy request wakes it and waits a minute or two instead of failing.
        # No fallbacks on purpose: heavy means heavy, so while ixian is gaming
        # (model-router answers 503 at once) heavy fails rather than quietly
        # answering from light. See modules/services/litellm.
        litellm = {
          enable = true;
          environmentFile = config.sops.templates."litellm.env".path;
          backends = {
            ixian = {
              apiBase = "http://127.0.0.1:${toString config.homelab.wakeProxy.port}/v1";
              models = lib.concatMap (size: [
                "qwen3.8-flash-next-${size}"
                "qwen3.8-flash-next-${size}-uncensored"
              ]) ["iq2_xs" "iq3_xxs" "iq3_s"];
              # Strata runs every size at 256K. Qwen thinks, so reasoning
              # counts against output; 32K is Qwen's recommended length.
              contextLength = 262144;
              maxOutputTokens = 32768;
              # Qwen3.8 is a vision model: Strata launches it with its picture
              # reader on the CPU (strata.vision), verified end-to-end through
              # this gateway on 2026-11-28 (a base64 PNG reached qwen3.8 and
              # came back described correctly). Qwen also thinks: Strata
              # answers with reasoning_content, at reasoning_effort = "low"
              # and reasoning_budget_tokens = 1024 (machines/ixian).
              supportsVision = true;
              supportsReasoning = true;
              # Shadow pricing: the local quants are based on Qwen3.8 Flash
              # Next, and Alibaba's first-party API lists it at $0.15/M input,
              # $0.47/M output (LiteLLM's dashscope/qwen3.8-flash entry,
              # checked 2026-11). The spend dashboard compares against this.
              pricing = {
                inputCostPerToken = 1.5e-7;
                outputCostPerToken = 4.7e-7;
              };
            };
            heartbeat = {
              apiBase = "http://heartbeat.dns.headscale.mantannest.com:${toString table.identities.llama-cpp.ports.api.number}/v1";
              models = [
                "gemma-4-e4b"
                "gemma-4-e4b-uncensored"
              ];
              # The ctx-size each model section pins on heartbeat
              # (homelab.services.llama-cpp.contextSize).
              contextLength = 16384;
              maxOutputTokens = 8192;
              # The Gemmas carry their mmproj projectors (modules/services/
              # llama-cpp), so heartbeat accepts images too. Thinking stays
              # off: that module's router passes enable_thinking=false to the
              # chat template, so requests get no reasoning_content and
              # clients should not offer thinking controls.
              supportsVision = true;
              # Shadow pricing: Google's API serves Gemma 4 free of charge, so
              # price against the hosted rate LiteLLM tracks (DeepInfra's
              # gemma-4-E4B-it: $0.02/M input, $0.10/M output, checked 2026-11).
              pricing = {
                inputCostPerToken = 2.0e-8;
                outputCostPerToken = 1.0e-7;
              };
            };
            # A second entry for the same llama.cpp router on heartbeat, so
            # the agent model's 64K per-section ctx-size (modules/services/
            # llama-cpp) is what clients see; LiteLLM tracks context per
            # backend, not per model.
            heartbeat-agent = {
              apiBase = "http://heartbeat.dns.headscale.mantannest.com:${toString table.identities.llama-cpp.ports.api.number}/v1";
              models = ["lfm3-1-7b"];
              # LFM3-1.7B has no projector in llama-cpp.models, so this backend
              # keeps supportsVision false, and its template's default thinking
              # is disabled the same way as the Gemmas' (enable_thinking=false).
              contextLength = 65536;
              maxOutputTokens = 32768;
              # Shadow pricing: OpenRouter's hosted listing of the same
              # checkpoint (liquid/lfm-3-1-7b: $0.08/M input, $0.20/M output,
              # checked 2026-11-18; LiteLLM's own table still only carries
              # the LFM2-era entries). OpenRouter also has a :free tier, but
              # a shadow rate wants the paid one.
              pricing = {
                inputCostPerToken = 8.0e-8;
                outputCostPerToken = 2.0e-7;
              };
            };
          };
          aliases = {
            # IQ3_XXS rather than IQ3_S: ixian's 2026-11-16 benchmark scored
            # every size 13/13, and IQ3_XXS is the faster, lighter one of the
            # indistinguishable set (see machines/ixian/_config.nix). IQ3_S
            # stays in the catalog, so a client naming it outright still gets
            # it after one model load.
            heavy = "qwen3.8-flash-next-iq3_xxs";
            heavy-uncensored = "qwen3.8-flash-next-iq3_xxs-uncensored";
            light = "gemma-4-e4b";
            light-uncensored = "gemma-4-e4b-uncensored";
            # Agentic model for harnesses (Hermes): tool calls measured
            # flawless on heartbeat and 64K context at 2-3x light's speed,
            # but it supplements light rather than replacing it (it invents
            # knowledge; see modules/services/llama-cpp). Deliberately no
            # fallback entry: an automatic agent -> heavy would defeat
            # reserving ixian for work the harness itself judges complex.
            agent = "lfm3-1-7b";
          };
          # Authentik app litellm (infra-tofu), limited to homelab-admins, who
          # are LiteLLM's proxy_admins. Clients use keys, not the UI.
          authentik = {
            enable = true;
            adminGroup = "homelab-admins";
          };
        };

        # The image store is on ZFS, so a reboot (root rollback) does not pull
        # the LiteLLM image again. mentat has only rpool.
        podman = {
          enable = true;

          zfs = {
            enable = true;
            dataset = "rpool/root/var/lib/containers";
          };
        };

        # Bare-metal host with a single NVMe: per-disk SMART health. No BMC, so
        # no IPMI exporter here.
        smartctl-exporter = {
          enable = true;
        };

        tailscale = {
          enable = true;
          randomPort = true;

          zfs = {
            enable = true;
          };
        };
      };
    };

    security = {
      acme = {
        certs = {
          # mentat sits on the VLAN whose port-53 traffic the LAN firewall
          # redirects to the internal resolvers (it is one of them), so lego's
          # direct check against Cloudflare's nameservers cannot be trusted
          # from here. Wait a fixed time instead, as ixian does; Let's Encrypt
          # validates from the public internet.
          ${config.networking.domain} = {
            extraLegoFlags = [
              "--dns.propagation-wait=60s"
            ];
          };
        };
      };
    };
  };
}
