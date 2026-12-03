# Matrix — federated messaging (Synapse homeserver + LiveKit RTC for calls).
# Sub-modules: synapse.nix (homeserver), rtc.nix (voice/video), caddy.nix (proxy).
{
  config,
  lib,
  ...
}: let
  homelabCfg = config.homelab;
  cfg = homelabCfg.services.matrix;

  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "matrix";

  rtcRange = registry.entry.ports.livekitRtc.range;

  rtcPorts = cfg.rtc.livekit.ports;
in {
  imports = [
    ./options.nix
    ./synapse.nix
    ./rtc.nix
    ./caddy.nix
    ./alloy.nix
  ];

  config = lib.mkMerge [
    # The RTC span is one Allocation, so its option pair is not Registry-backed (see
    # ./options.nix); this is what keeps both ends, and the firewall range and LiveKit
    # settings derived from them, on the row. Checked whatever Matrix is doing on this
    # host, the way lib/registry-option-check.nix judges a disabled service's options
    # too.
    {
      assertions = [
        {
          assertion =
            rtcPorts.rtcPortRangeStart
            == rtcRange.from
            && rtcPorts.rtcPortRangeEnd == rtcRange.to;
          message = ''
            homelab.services.matrix.rtc.livekit.ports.rtcPortRangeStart/End span
            ${toString rtcPorts.rtcPortRangeStart}-${toString rtcPorts.rtcPortRangeEnd},
            not the range identity matrix's livekitRtc Allocation holds in
            lib/registry.nix (${toString rtcRange.from}-${toString rtcRange.to}).
            Change the span there; a host needing a different span is a new identity.
          '';
        }
      ];
    }

    {
      networking = {
        firewall = lib.mkIf cfg.openFirewall {
          allowedTCPPorts =
            lib.optionals cfg.synapse.enable [
              cfg.synapse.listenPort
              cfg.synapse.mas.http.web.port
              cfg.synapse.mas.http.health.port
            ]
            ++ lib.optionals cfg.rtc.enable [
              rtcPorts.tcpPort
            ];

          allowedUDPPortRanges = lib.optionals cfg.rtc.enable [
            {
              from = rtcPorts.rtcPortRangeStart;
              to = rtcPorts.rtcPortRangeEnd;
            }
          ];
        };
      };
    }
  ];
}
