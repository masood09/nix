# PROTOTYPE (wayfinder #148), throwaway: how a module reads its own numbers
# under shape (a). Excerpt of modules/services/actual/options.nix.
#
# The option stays (so a host *could* override), but its default is the
# Registry row. A per-host assertion then checks the bound value still equals
# the Registry, which turns a silent override into a build failure.
{lib, ...}: let
  registry = import ./registry.nix {inherit lib;};
  alloc = registry.identities.actual;
in {
  options = {
    homelab = {
      services = {
        actual = {
          enable = lib.mkEnableOption "Actual Budget";

          listenPort = lib.mkOption {
            type = lib.types.port;
            default = alloc.ports.http.number;
            readOnly = true; # or: overridable + assertion; the open question
            description = "Port on which Actual listens (from the Registry).";
          };

          userId = lib.mkOption {
            type = lib.types.ints.u16;
            default = alloc.uid.number;
            readOnly = true;
            description = "UID/GID for the Actual service user (from the Registry).";
          };
        };
      };
    };
  };
}
