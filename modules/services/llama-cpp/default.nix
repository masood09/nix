# llama.cpp — Gemma 4 E4B behind an OpenAI-compatible llama-server API (and
# llama-server's built-in web UI).
#
# Wraps the upstream nixpkgs `services.llama-cpp` module (hardening,
# PrivateDevices = false for GPU access), with a static user instead of its
# DynamicUser (see below). The model and projector are pinned fixed-output
# derivations in /nix/store, so there is no state to persist and no dataset.
#
# Router mode: llama-server starts with no model and a preset INI listing
# every entry of `models`; each section name is an API model id. A request
# names its model, and the router starts that model as a child llama-server
# on an ephemeral loopback port and proxies to it. Requests in router mode must
# carry "model" ("model name is missing" otherwise); the web UI has a picker.
# Only one model fits the P1000's 4 GiB, so --models-max 1: should a second
# model be added, a request for it queues; the busy one is never interrupted,
# it is evicted once its last request ends (10 s to stop gracefully; one still
# loading is killed at once), and then the queued model loads, ~25 s from the
# page cache. A queued request has no server-side timeout, but a client's own
# read timeout still applies during a swap. At startup the router also runs one
# short-lived child per model to measure its memory (log noise, a few seconds).
#
# Memory accounting is by count only (no --models-memory-margin), so a model
# that does not fit is loaded anyway and runs out of memory. The quantization
# was chosen by a load test at the pinned context. The context and KV type
# are per-model preset section keys, not router command-line arguments: the
# command line would override every section (checked on b12110: a section's
# ctx-size starts its child at that n_ctx_slot with the router passing none).
#
# Model (benchmarked on heartbeat 2026-11-16, 13 ChatGPT-style prompts with
# thinking off, scored 0/0.5/1 each):
#   gemma-4-e4b             Google's QAT Q4_0 (rev 4b4a2c1d). Best of eight
#                           models that fit the card, 11.5/13: tied Qwen3.5-4B
#                           with the least serious mistakes, and the only one to
#                           decline a made-up novel instead of inventing it.
#                           3419 MiB VRAM at 32k; decode 18 t/s (15.6 at 8k
#                           deep), prompt eval 239 t/s (89 at 8k).
#
# Thinking: Gemma's template thinks when llama.cpp's Jinja path enables it, so
# `enable_thinking: false` goes to the template, and answers start straight
# away (one test answer: 84 tokens instead of 351). llama.cpp 1.1.0 accepts
# this kwarg with a deprecation warning towards --reasoning on /
# --reasoning off, and these numbers came through the kwarg, so the switch needs
# a re-measure (see docs/agents/tech-debt.md).
#
# Vision: the model carries its own projector (mmproj, ~945 MB f16, same
# repository revision), so requests may include images. The projector runs on
# the CPU (--no-mmproj-offload): its 593 MiB buffer does not fit on the P1000
# next to the model even at 16K context. Measured 2026-11-17 on a 1280 px
# photo: ~10 s to encode and read it, then ~17 tok/s, with sensible tags.
#
# Memory on the P1000: llama.cpp keeps the input layer, i.e. the large
# per-layer embedding tables of the E-series, on the CPU, so the GPU holds
# about 3.3-3.5 GiB of each ~5.2 GB file. Most layers use a 512-token sliding
# window, so the f16 cache stays small. With a model loaded, a concurrent
# Jellyfin NVENC transcode may fail to allocate. Accepted: transcoding on
# heartbeat is rare.
#
# Package: llama-cpp-vulkan from nixpkgs-unstable (1.1.0), substituted from
# cache.nixos.org; that is the build the models were tested on. The stable
# build this ran on before (9190) could not load the previous model (MiniCPM5),
# and 26.11 stable's 1.0.0 has not been tested with the current models, so this
# override needs a test on a stable build, not just a version check.
#
# Upstream module API: nixpkgs 26.11's `services.llama-cpp` takes freeform
# `settings`, one entry per llama-server argument, and `models-preset` is a path
# to the INI rather than a Nix attribute set — 26.05's `modelsPreset` and
# `extraFlags` are both removed there. The INI written here is what 26.05
# generated from the attribute set, byte for byte.
#
# `settings` renders alphabetically by key, not in the order they are written
# here (the old flag list kept write order), and a false bool renders as no flag
# at all rather than `--flag off`, so a flag that must be absent is left out of
# the attribute set instead of set false.
#
# Backend: Vulkan. The legacy_580 NVIDIA ICD reports Vulkan 1.4 on Pascal,
# above llama.cpp's 1.2 floor. Vulkan also enumerates heartbeat's Intel UHD
# 630 iGPU first (Vulkan0, reporting host RAM as its memory), so --device
# pins the models to the P1000 (Vulkan1). A CUDA build is the fallback if
# Vulkan regresses: nixpkgs' cudaPackages is 12.9, which still targets sm_61.
# cudaCapabilities is a nixpkgs config setting, not a llama-cpp override
# argument, so take llama-cpp from a nixpkgs instance with
# config = { allowUnfree = true; cudaSupport = true; cudaCapabilities = ["6.1"]; }.
# That build is local (unfree, not cached).
#
# NVIDIA's Vulkan driver compiles shaders with a JIT that needs a writable +
# executable mapping, denied by the default W^X hardening (journal at start:
# "JIT session error: Permission denied"), so the unit below turns
# MemoryDenyWriteExecute off. A CUDA build would need the same.
#
# GPU access needs no unit override: heartbeat exposes no /dev/dri render
# node, and NVIDIA's /dev/nvidia* nodes are 0666.
#
# The unit runs as a static llama-cpp user instead of upstream's DynamicUser,
# only so it can own apiKeyFile: a dynamic UID cannot be the owner of a sops
# secret. Everything else in upstream's sandbox is kept. systemd moves the
# State/CacheDirectory out of /var/lib/private on its own when DynamicUser
# goes off.
{
  config,
  inputs,
  lib,
  pkgs,
  utils,
  ...
}: let
  cfg = config.homelab.services.llama-cpp;

  llamaPackage = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.llama-cpp-vulkan;

  # systemd splits an ExecStart line itself, and a quote it has to protect there
  # is dropped before the argument reaches the program: `--chat-template-kwargs
  # {"enable_thinking":false}` arrives as {enable_thinking:false}, which
  # llama-server rejects (parse error at line 1 column 2, exit 1, and the unit
  # restarts forever). nixpkgs' llama-cpp module writes `settings` values into
  # that line verbatim; 26.05's module quoted them with `utils.escapeSystemdExecArgs`
  # and the rewrite onto `settings` lost it. So the values that systemd would
  # alter are quoted here, and the ones it would not are left alone, which keeps
  # a plain store path a plain store path (its Nix context is what ci-hosts-check
  # reads to prove the model files reach a host).
  systemdSafe = value: builtins.match "[A-Za-z0-9._/:+,=-]+" value != null;

  escapeSetting = value:
    if lib.isString value && !systemdSafe value
    then utils.escapeSystemdExecArg value
    else value;

  fetchGguf = f:
    if cfg.placeholderModels
    then "${pkgs.writeText f.name "placeholder\n"}"
    else "${pkgs.fetchurl {inherit (f) name url hash;}}";

  # One preset section per model; the section name is the API model id. Preset
  # keys are llama-server arguments without their leading dashes, so a model
  # with a vision projector gets its own `mmproj` here. Context and KV type
  # ride in the section (verified on b12110: a section's ctx-size starts its
  # child at that n_ctx_slot): the router's command line overrides every
  # section, so per-model values have no other carrier and the router itself
  # must not pass those arguments.
  modelsPreset = lib.mapAttrs (id: m:
    {
      model = fetchGguf m;
      load-on-startup = lib.boolToString (id == cfg.defaultModel);
      # `or` does not substitute here: the submodule always carries these
      # keys, defaulted to null. Check for null explicitly (b12110 bit us:
      # a section with ctx-size = null spawns its child with an empty
      # --ctx-size and the load fails).
      ctx-size = toString (
        if m.contextSize == null
        then cfg.contextSize
        else m.contextSize
      );
      cache-type-k =
        if m.cacheType == null
        then cfg.cacheType
        else m.cacheType;
      cache-type-v =
        if m.cacheType == null
        then cfg.cacheType
        else m.cacheType;
    }
    // lib.optionalAttrs (m.mmproj != null) {
      mmproj = fetchGguf m.mmproj;
    })
  cfg.models;

  hasVision = lib.any (m: m.mmproj != null) (lib.attrValues cfg.models);

  # The preset file llama-server reads: 26.11's module passes
  # `--models-preset <path>`, so the attribute set becomes an INI here.
  modelsPresetFile = pkgs.writeText "llama-models.ini" (lib.generators.toINI {} modelsPreset);
in {
  imports = [
    ./options.nix
  ];

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.models ? ${cfg.defaultModel};
        message = "homelab.services.llama-cpp.defaultModel (${cfg.defaultModel}) must be one of homelab.services.llama-cpp.models: ${lib.concatStringsSep ", " (lib.attrNames cfg.models)}.";
      }
      {
        assertion = lib.elem cfg.listenAddress ["127.0.0.1" "::1" "localhost"] || cfg.apiKeyFile != null;
        message = "homelab.services.llama-cpp listens on ${cfg.listenAddress}: set apiKeyFile, or the API is open to that network.";
      }
    ];

    users = {
      users = {
        llama-cpp = {
          isSystemUser = true;
          group = "llama-cpp";
          uid = cfg.userId;
        };
      };

      groups = {
        llama-cpp = {
          gid = cfg.groupId;
        };
      };
    };

    networking = {
      firewall = lib.mkIf cfg.openFirewall (
        if cfg.firewallInterfaces == []
        then {
          allowedTCPPorts = [cfg.listenPort];
        }
        else {
          interfaces = lib.genAttrs cfg.firewallInterfaces (_: {
            allowedTCPPorts = [cfg.listenPort];
          });
        }
      );
    };

    services = {
      llama-cpp = {
        enable = true;
        package = llamaPackage;

        # One entry per llama-server argument, as upstream's freeform `settings`
        # takes them. Values are strings so the flags read as they did when this
        # module assembled them by hand (floats would render as 1.000000).
        #
        # --ctx-size and --cache-type-k/v must NOT appear here: the router's
        # command line overrides every preset section, so the per-model values
        # have no other carrier.
        settings = lib.mapAttrs (_: escapeSetting) (
          {
            models-preset = "${modelsPresetFile}";
            host = cfg.listenAddress;
            port = cfg.listenPort;

            # Model instances inherit these flags from the router.
            models-max = "1"; # One model resident at a time: two do not fit the 4 GiB card.
            parallel = "1"; # One slot, so the whole context belongs to one request.
            # Weights and KV cache on the P1000 (not the iGPU).
            inherit (cfg) device;
            n-gpu-layers = "99";
            flash-attn = "on";

            jinja = true;
            chat-template-kwargs = builtins.toJSON {enable_thinking = false;};

            # Google's recommended sampling for Gemma 4.
            temp = "1.0";
            top-p = "0.95";
            top-k = "64";
          }
          // lib.optionalAttrs (cfg.apiKeyFile != null) {
            api-key-file = cfg.apiKeyFile;
          }
          // lib.optionalAttrs (hasVision && !cfg.mmprojOffload) {
            # The projector does not fit on the P1000 next to the model (see
            # mmprojOffload), so image encoding runs on the CPU.
            no-mmproj-offload = true;
          }
          // cfg.extraSettings
        );
      };
    };

    systemd = {
      services = {
        llama-cpp = {
          # The system user's HOME is /var/empty, so the NVIDIA driver's shader
          # cache would land on a read-only path and be disabled.
          environment = {
            XDG_CACHE_HOME = "/var/cache/llama-cpp";
          };

          serviceConfig = {
            # Needs the W^X exception: see the shader-JIT note in the header.
            MemoryDenyWriteExecute = lib.mkForce false;

            # Static user, so apiKeyFile can be owned by it (see header).
            DynamicUser = lib.mkForce false;
            User = "llama-cpp";
            Group = "llama-cpp";
          };
        };
      };
    };
  };
}
