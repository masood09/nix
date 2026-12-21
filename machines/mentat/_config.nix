# Homelab options — secondary DNS (Blocky + Unbound) and the LiteLLM gateway.
{
  config,
  lib,
  ...
}: let
  table = import ../../lib/registry.nix;

  # The QwenCloud Token Plan has its own host and key: a pay-as-you-go key or
  # address does not work with it, and the general address bills per token.
  # Qwen accepts up to 128K of output; 32K is what clients are told, as for
  # local-qwen.
  tokenPlan = name: model: pricing: {
    apiBase = "https://token-plan.maas.qwencloudapi.com/compatible-mode/v1";
    apiKeyEnv = "QWENCLOUD_TOKEN_PLAN_KEY";
    models = {
      ${name} = model;
    };
    contextLength = 1000000;
    maxOutputTokens = 32768;
    supportsVision = true;
    supportsReasoning = true;
    inherit pricing;
  };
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

        # Gateway for ixian (local-qwen) and heartbeat (local-gemma, 24/7),
        # reached over the tailnet with the shared backend key. ixian is
        # reached through the local wake proxy (_wol.nix): if ixian has
        # suspended itself, a local-qwen request wakes it and waits a minute or
        # two instead of failing. No fallbacks on purpose: a name means that
        # model, so while ixian is gaming (model-router answers 503 at once)
        # local-qwen fails rather than quietly answering from somewhere else.
        # See modules/services/litellm.
        litellm = {
          enable = true;
          environmentFile = config.sops.templates."litellm.env".path;
          backends = {
            ixian = {
              apiBase = "http://127.0.0.1:${toString config.homelab.wakeProxy.port}/v1";
              # One set of weights: the second name turns on the speed
              # projection (modules/services/model-router).
              models = {
                local-qwen = "qwen3.8-flash-next-iq3_xxs";
                local-qwen-uncensored = "qwen3.8-flash-next-iq3_xxs-uncensored";
              };
              # Strata runs at 256K. Qwen thinks, so reasoning counts against
              # output; 32K is Qwen's recommended length.
              contextLength = 262144;
              # A long session's prefill gets slow on ixian well before 256K,
              # so Pi compacts at 128K.
              clientContextLimit = 131072;
              maxOutputTokens = 32768;
              # Qwen3.8 is a vision model: Strata launches it with its picture
              # reader on the CPU (strata.vision), verified end-to-end through
              # this gateway on 2026-11-28 (a base64 PNG reached qwen3.8 and
              # came back described correctly). Qwen also thinks: Strata
              # answers with reasoning_content, at reasoning_effort = "low"
              # and reasoning_budget_tokens = 1024 (machines/ixian).
              supportsVision = true;
              supportsReasoning = true;
              supportsReasoningBudget = true;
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
              models = {
                local-gemma = "gemma-4-e4b";
              };
              # The ctx-size the model section pins on heartbeat
              # (homelab.services.llama-cpp.contextSize).
              contextLength = 16384;
              maxOutputTokens = 8192;
              # Gemma carries its mmproj projector (modules/services/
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
            # QwenCloud Token Plan (tokenPlan, above). Prompts leave the
            # homelab, so nothing falls back to these; a client gets them by
            # naming them. One backend per model, for its price: the plan
            # charges Credits, so the spend dashboard carries the
            # pay-as-you-go list price (Singapore, checked 2026-12-21).
            qwencloud-max = tokenPlan "cloud-qwen-max" "qwen4-max" {
              inputCostPerToken = 1.5e-6;
              outputCostPerToken = 4.5e-6;
            };
            qwencloud-flash = tokenPlan "cloud-qwen-flash" "qwen3.8-flash" {
              inputCostPerToken = 1.5e-7;
              outputCostPerToken = 4.7e-7;
            };
          };
          # Images on the same plan, through its own endpoint: the chat address
          # does not serve them. Priced at the 1K list price.
          imageModels = {
            cloud-qwen-image = {
              model = "dashscope/qwen-image-3.0-pro";
              apiBase = "https://token-plan.maas.qwencloudapi.com/api/v1/services/aigc/multimodal-generation/generation";
              apiKeyEnv = "QWENCLOUD_TOKEN_PLAN_KEY";
              costPerImage = 4.0e-2;
            };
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
              "--dns.propagation.wait=60s"
            ];
          };
        };
      };
    };
  };
}
