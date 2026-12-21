# Options — llama.cpp router serving Gemma 4 E4B (listen address, models with
# per-model context and KV cache, vision projectors).
{lib, ...}: let
  fileOptions = {
    name = lib.mkOption {
      type = lib.types.str;
      description = "File name of the GGUF in the Nix store (fetchurl's name).";
    };

    url = lib.mkOption {
      type = lib.types.str;
      description = "Download URL of the GGUF, pinned to a repository revision.";
    };

    hash = lib.mkOption {
      type = lib.types.str;
      description = "SRI hash of the GGUF.";
    };
  };

  modelType = lib.types.submodule {
    options =
      fileOptions
      // {
        mmproj = lib.mkOption {
          type = lib.types.nullOr (lib.types.submodule {
            options = fileOptions;
          });
          default = null;
          description = ''
            Vision projector (mmproj GGUF) matching this model, from the same
            repository revision. With it the model accepts images; without it
            it is text-only.
          '';
        };

        contextSize = lib.mkOption {
          type = lib.types.nullOr lib.types.ints.positive;
          default = null;
          description = ''
            Context length for this model, written as its preset section's
            ctx-size key. Null means homelab.services.llama-cpp.contextSize.
            The router's own command line overrides every section, so models
            that share the card at different contexts each pin their own in
            their section (never in settings).
          '';
        };

        cacheType = lib.mkOption {
          type = lib.types.nullOr (lib.types.enum [
            "f16"
            "q8_0"
            "q4_0"
          ]);
          default = null;
          description = ''
            KV cache type (K and V) for this model, as the section's
            cache-type-k and cache-type-v keys. Null means the global
            cacheType. Quantized types need flash attention, which the module
            already enables.
          '';
        };
      };
  };
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "llama-cpp";
in {
  options = {
    homelab = {
      services = {
        llama-cpp = {
          enable = lib.mkEnableOption "llama.cpp router serving local chat models on the GPU.";

          listenAddress = lib.mkOption {
            type = lib.types.str;
            default = "127.0.0.1";
            description = ''
              Address llama-server listens on. Loopback by default. Any other
              address requires apiKeyFile, since the API is otherwise open.
            '';
          };

          listenPort = registry.option lib.types.port;

          apiKeyFile = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = lib.literalExpression ''config.sops.secrets."llm/backend-key".path'';
            description = ''
              File of API keys, one per line (llama-server --api-key-file).
              Requests must then send one as a Bearer token; /health stays
              open. It must be readable by the llama-cpp user.
            '';
          };

          openFirewall = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Whether to open listenPort in the firewall.";
          };

          firewallInterfaces = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [];
            example = ["tailscale0"];
            description = "Interfaces to open listenPort on. Empty means every interface.";
          };

          userId = registry.option lib.types.ints.u16;

          groupId = registry.option lib.types.ints.u16;

          models = lib.mkOption {
            type = lib.types.attrsOf modelType;
            default = {
              gemma-4-e4b = {
                name = "gemma-4-E4B_q4_0-it.gguf";
                url = "https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf/resolve/4b4a2c1d584be7264f87aac328a1bc739ce81b6c/gemma-4-E4B_q4_0-it.gguf";
                hash = "sha256-Z2w1Bw222+Uvk+nIZO4Puk7d6pS5yHXZyxDa/0U/uu4=";
                mmproj = {
                  name = "gemma-4-E4B-it-mmproj.gguf";
                  url = "https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf/resolve/4b4a2c1d584be7264f87aac328a1bc739ce81b6c/gemma-4-E4B-it-mmproj.gguf";
                  hash = "sha256-dJijfLYZ5V8vz4frkx9W6ZOJ7W1DLkxcZhEGlMDWVXg=";
                };
              };
            };
            description = ''
              Models the router offers, keyed by API model id (the `model` a
              request names and the INI section name). Only one is loaded at a
              time (--models-max 1); a request for another swaps it in.
            '';
          };

          placeholderModels = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = ''
              Put small placeholder files in place of the models and projectors,
              so the host builds without downloading them. Only for flake.nix's
              `ciHosts`: llama-server cannot load a placeholder.
            '';
          };

          defaultModel = lib.mkOption {
            type = lib.types.str;
            default = "gemma-4-e4b";
            description = "Key of `models` loaded when the service starts.";
          };

          contextSize = lib.mkOption {
            type = lib.types.ints.positive;
            default = 16384;
            description = ''
              Default context length in tokens, written as each preset
              section's ctx-size for models that leave their contextSize
              null. A model's native maximum may be larger (Gemma 4 E4B's is
              131072). Measured on the P1000 with the
              vision projector on the CPU (2026-11-17, gemma-4-e4b): at
              16384, 3149 MiB idle, a 1773-token prompt read at 196 tok/s
              and a photo in 10.2 s; at 32768, 3422 MiB, 127 tok/s and
              12.2 s. Generation was ~17 tok/s in both. The clients
              (Karakeep among them) send ~2K-token prompts, so
              16384 is enough and faster.
            '';
          };

          mmprojOffload = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = ''
              Put the vision projectors on the GPU. Off: on the 4 GiB P1000 the
              projector's 593 MiB buffer does not fit next to the model even at
              16K context (Vulkan ErrorOutOfDeviceMemory at start), so it runs
              on the CPU and only image encoding uses it (~10 s a photo).
            '';
          };

          device = lib.mkOption {
            type = lib.types.str;
            default = "Vulkan1";
            example = "CUDA0";
            description = ''
              llama.cpp offload device (`llama-server --list-devices`). On
              heartbeat, Vulkan0 is the Intel iGPU and Vulkan1 the Quadro P1000.
            '';
          };

          cacheType = lib.mkOption {
            type = lib.types.enum ["f16" "q8_0" "q4_0"];
            default = "f16";
            description = ''
              KV cache type for both K and V, written as each preset section's
              cache-type-k and cache-type-v for models that leave their
              cacheType null. f16 fits at 16384 on the P1000; quantized types
              need flash attention, which the module enables.
            '';
          };

          extraSettings = lib.mkOption {
            type = lib.types.attrsOf (lib.types.oneOf [
              lib.types.str
              lib.types.int
              lib.types.bool
              lib.types.path
            ]);
            default = {};
            description = ''
              Extra llama-server arguments, merged into the ones this module
              sets (model instances inherit them). Keys are llama-server
              arguments without their leading dashes, as upstream's
              services.llama-cpp.settings takes them.
            '';
          };
        };
      };
    };
  };

  # Set even where the service is off: the options have no default.
  config = {
    homelab = {
      services = {
        llama-cpp = {
          listenPort = registry.entry.ports.api.number;
          userId = registry.entry.uid.number;
          groupId = registry.gid;
        };
      };
    };
  };
}
