# The hosts for CI to build (flake.nix's `ciHosts`), judged by `just test`: every
# NixOS host is there, each carries the fixed revision stamp, and none refers to
# llama-cpp's model files. Each failure would otherwise only show as a host CI
# skips, a fleet that changes on every commit, or gigabytes of downloads. It also judges
# whether the hosts meant to use guild's binary cache are set up for it. Only
# option values are read, so nothing is built and no host's system derivation is
# forced. A model reaching a host other than through llama-server's preset is not
# seen here.
{
  pkgs,
  # The NixOS hosts as flake.nix builds them for deployment, without the
  # installer ISO.
  hosts,
  # The same hosts for CI to build.
  ciHosts,
}: let
  inherit (pkgs) lib;

  present = lib.intersectLists (lib.attrNames hosts) (lib.attrNames ciHosts);
  missing = lib.subtractLists present (lib.attrNames hosts);

  # Compared with the constants themselves: a stamp that only differs from the
  # deployed one could still change with every commit.
  stamp = import ./eval-diff-stamp.nix {inherit lib;};
  unpinned = lib.filter (name: let
    inherit (ciHosts.${name}) config;
  in
    config.system.configurationRevision
    != stamp.system.configurationRevision.content
    || config.homelab.services.alloy.flakeCommitTimestamp != stamp.homelab.services.alloy.flakeCommitTimestamp.content)
  present;

  # The derivations llama-server's preset refers to: the model files.
  modelFiles = config:
    lib.attrNames (builtins.getContext (builtins.toJSON config.services.llama-cpp.modelsPreset));

  # Only hosts running the service: reading `modelsPreset` on ixian throws, because
  # its newer upstream module removed the option.
  serving = lib.filter (name: hosts.${name}.config.homelab.services.llama-cpp.enable) present;
  unseen = lib.filter (name: modelFiles hosts.${name}.config == []) serving;
  withModels = lib.filter (name:
    lib.intersectLists (modelFiles hosts.${name}.config) (modelFiles ciHosts.${name}.config) != [])
  serving;

  # The hosts that download from guild's binary cache. Written out here rather than
  # read from the hosts, so that one losing a setting is noticed. Without `fallback` a
  # download that fails partway stops the build, and without the short timeout a host
  # waits over a minute for guild when it is off.
  cacheUsers = ["ixian" "sonic" "usul" "watchfulsystem"];
  withoutCache = lib.filter (name: let
    inherit (hosts.${name}.config.nix) settings;
  in
    !(lib.elem "https://cache.mantannest.com/fleet" settings.substituters
      && lib.elem "fleet:Fn9YWgw7hLj17+2KiTnaGp8yfu5LVWHvcJ+z6hub4nc=" settings.trusted-public-keys
      && settings.fallback or false
      && settings.connect-timeout or null == 5))
  cacheUsers;

  problem = names: text:
    lib.optional (names != []) "CI hosts: ${lib.concatStringsSep ", " names}: ${text}";

  problems =
    problem missing "missing from ciHosts, so CI would never build it."
    ++ problem unpinned "does not carry the fixed revision stamp in ciHosts, so every commit could change it."
    ++ problem unseen "no model files found in the deployed host's preset, so this check cannot tell whether ciHosts leaves them out."
    ++ problem withModels "needs llama-cpp's model files in ciHosts, so CI would download them."
    ++ problem withoutCache "is meant to use guild's binary cache, but lacks its address, its key, `fallback` or the 5-second `connect-timeout`.";
in
  if problems == []
  then pkgs.runCommandLocal "ci-hosts" {} "touch $out"
  else throw (lib.concatStringsSep "\n\n" problems)
