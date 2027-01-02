# usul — ThinkPad T14 Gen 3 laptop, NixOS desktop with Niri compositor.
# Single NVMe root, LUKS-encrypted ext4 with tmpfs impermanence.
{
  imports = [
    ./disko
    ./hardware-configuration.nix
    ./_config.nix
    ./_bambu-studio.nix
    ./_niri.nix
    ./_networking.nix
    ./_printer.nix
    ./_secrets.nix
    ./_sim-tools.nix
    ./_zen.nix

    ./../../modules/nixos
    ./../../modules/home-manager
  ];

  homelab = {
    disks = {
      root = [
        "nvme-Patriot_M.2_P300_512GB_P300WCBA24090657926"
      ];
    };
  };
}
