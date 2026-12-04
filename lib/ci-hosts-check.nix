# The hosts for CI to build (flake.nix's `ciHosts`), judged by `just test`: every
# NixOS host is there, each carries the fixed revision stamp, none refers to
# llama-cpp's model files and llama-server's command line keeps its quoting. Each
# failure would otherwise only show as a host CI skips, a fleet that changes on
# every commit, gigabytes of downloads, or a service that exits 1 on boot. It also
# judges whether every NixOS host is set up to download from guild's binary cache.
# Only option values are read, so nothing is built and no host's system derivation
# is forced. A model reaching a host other than through llama-server's preset is
# not seen here.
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

  # The derivations llama-server's preset refers to: the model files, which
  # reach the INI's context through the paths interpolated into its sections.
  modelFiles = config:
    lib.attrNames (builtins.getContext (toString config.services.llama-cpp.settings.models-preset));

  # Only hosts running the service: a host without it has no preset at all, and
  # reading one would report "no model files" rather than "not applicable".
  serving = lib.filter (name: hosts.${name}.config.homelab.services.llama-cpp.enable) present;
  unseen = lib.filter (name: modelFiles hosts.${name}.config == []) serving;
  withModels = lib.filter (name:
    lib.intersectLists (modelFiles hosts.${name}.config) (modelFiles ciHosts.${name}.config) != [])
  serving;

  # Whether a llama-cpp setting value can reach llama-server whole through the
  # unit line: either a word systemd's ExecStart splitter leaves alone, or one
  # quoted with its inner quotes escaped. nixpkgs' llama-cpp module writes
  # `settings` values into the line verbatim, and systemd drops a quote it has to
  # protect, so an unquoted JSON flag arrives as {enable_thinking:false} and
  # llama-server exits 1 on the parse error rather than serving anything.
  systemdWhole = value:
    if !lib.isString value
    then true
    else if builtins.match "[A-Za-z0-9._/:+,=-]+" value != null
    then true
    else builtins.match "\"[^\"\\\\]*(\\\\.[^\"\\\\]*)*\"" value != null;
  unquoted = lib.filter (name:
    lib.any (value: !systemdWhole value) (lib.attrValues hosts.${name}.config.services.llama-cpp.settings))
  serving;

  # Every NixOS host downloads from guild's binary cache, guild itself included: #220
  # decided the whole fleet joins, the cache server and the Headscale host both among
  # them. Read from the fleet rather than written out, so a new host is checked before
  # it is deployed rather than silently left without the cache. The names come from
  # `hosts`, but the settings checked below are the ones a host actually ends up with, so
  # a host that loses one is still noticed. Without `fallback` a download that fails
  # partway stops the build, and without the short timeout a host waits over a minute for
  # guild when it is off.
  cacheUsers = lib.attrNames hosts;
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
    ++ problem unquoted "passes llama-server a setting value whose quotes systemd strips from its command line."
    ++ problem withoutCache "must download from guild's binary cache, but lacks its address, its key, `fallback` or the 5-second `connect-timeout`.";
in
  if problems == []
  then pkgs.runCommandLocal "ci-hosts" {} "touch $out"
  else throw (lib.concatStringsSep "\n\n" problems)
