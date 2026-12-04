# Downloads from guild's binary cache, which CI fills. Its name resolves only on the
# tailnet and the home network, so a host has to carry on without it.
{
  config,
  lib,
  ...
}: {
  options = {
    homelab = {
      guildCache = {
        enable = lib.mkEnableOption "downloading from guild's binary cache";
      };
    };
  };

  config = lib.mkIf config.homelab.guildCache.enable {
    nix = {
      settings = {
        # Last, so that the public caches win a tie.
        substituters = lib.mkAfter ["https://cache.mantannest.com/fleet"];
        trusted-public-keys = ["fleet:Fn9YWgw7hLj17+2KiTnaGp8yfu5LVWHvcJ+z6hub4nc="];

        # Give up each attempt to reach a cache after 5 seconds, not 15.
        connect-timeout = 5;
        # Build what a cache fails to deliver, instead of stopping.
        fallback = true;
      };
    };
  };
}
