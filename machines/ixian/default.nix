# ixian — AMD desktop hardware for AI inference and a Steam Gaming Mode
# console, built from nixos-unstable for Jovian.
{inputs, ...}: {
  imports = [
    # Jovian's module installs a package overlay, so it is imported here
    # rather than in sharedNixOSModules to keep it off every other host.
    inputs.jovian.nixosModules.default

    ./disko
    ./hardware-configuration.nix
    ./_config.nix
    ./_controller-wake.nix
    ./_sim-tools.nix
    ./_display-output.nix
    ./_game-state.nix
    ./_gamectl.nix
    ./_moza-vm.nix
    ./_networking.nix
    ./_secrets.nix
    ./_sim-wake.nix
    ./_suspend.nix
    ./_users.nix
    ./_wheel-nav.nix

    ./../../modules/nixos
    ./../../modules/home-manager
  ];

  homelab = {
    disks = {
      root = [
        "nvme-CT1000P3PSSD8_24504CBE7C25"
      ];

      data = [
        "nvme-CT1000P3PSSD8_24504CBE7C73"
      ];
    };
  };
}
