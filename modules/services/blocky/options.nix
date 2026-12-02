# Options — Blocky DNS proxy (ports, upstream resolvers, Unbound).
{
  config,
  lib,
  ...
}: let
  registry = (import ../../../lib/registry-option.nix {inherit lib;}).forIdentity "blocky";
in {
  options = {
    homelab = {
      services = {
        blocky = {
          enable = lib.mkEnableOption "Whether to enable Blocky.";

          openFirewall = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Whether to open DNS ports in the firewall.";
          };

          metrics = {
            enable = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Whether to enable Prometheus metrics endpoint.";
            };

            listenPort = registry.option lib.types.port;

            openFirewall = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Whether to open the metrics port in the firewall.";
            };
          };

          # The helper's pattern cannot apply here: this option names the addresses
          # to bind as well as the port, so it holds a list rather than the single
          # Number a Registry-backed option carries, and no host can be trusted to
          # keep the port in it. The port is therefore the table's own, set under
          # config below, and ./default.nix asserts that every entry carries it.
          dnsListen = lib.mkOption {
            type = lib.types.listOf (lib.types.oneOf [lib.types.port lib.types.str]);
            description = ''
              Blocky DNS listen addresses, every one on the port identity blocky's
              dns Allocation holds (lib/registry.nix). Each entry can be:
                - that port alone, which listens on every address: 53
                - an address+port: "10.0.20.10:53"
                - wildcard: ":53"
                - IPv6: "[::1]:53"
            '';
            example = [":53" "[::]:53"];
          };

          upstreamDefault = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default =
              if config.homelab.services.blocky.unbound.enable
              then ["127.0.0.1:${toString config.homelab.services.blocky.unbound.port}"]
              else ["10.0.20.1"];
            description = "Default upstream resolver(s) for Blocky.";
          };

          denylists = lib.mkOption {
            type = lib.types.attrsOf (lib.types.listOf lib.types.str);
            default = {
              suspicious = [
                "https://raw.githubusercontent.com/PolishFiltersTeam/KADhosts/master/KADhosts.txt"
                "https://raw.githubusercontent.com/FadeMind/hosts.extras/master/add.Spam/hosts"
                "https://v.firebog.net/hosts/static/w3kbl.txt"
              ];
              ads = [
                "https://adaway.org/hosts.txt"
                "https://v.firebog.net/hosts/AdguardDNS.txt"
                "https://v.firebog.net/hosts/Admiral.txt"
                "https://raw.githubusercontent.com/anudeepND/blacklist/master/adservers.txt"
                "https://v.firebog.net/hosts/Easylist.txt"
                "https://pgl.yoyo.org/adservers/serverlist.php?hostformat=hosts&showintro=0&mimetype=plaintext"
                "https://raw.githubusercontent.com/FadeMind/hosts.extras/master/UncheckyAds/hosts"
                "https://raw.githubusercontent.com/bigdargon/hostsVN/master/hosts"
              ];
              tracking = [
                "https://v.firebog.net/hosts/Easyprivacy.txt"
                "https://v.firebog.net/hosts/Prigent-Ads.txt"
                "https://raw.githubusercontent.com/FadeMind/hosts.extras/master/add.2o7Net/hosts"
                "https://raw.githubusercontent.com/crazy-max/WindowsSpyBlocker/master/data/hosts/spy.txt"
                "https://hostfiles.frogeye.fr/firstparty-trackers-hosts.txt"
              ];
              malicious = [
                "https://raw.githubusercontent.com/DandelionSprout/adfilt/master/Alternate%20versions%20Anti-Malware%20List/AntiMalwareHosts.txt"
                "https://v.firebog.net/hosts/Prigent-Crypto.txt"
                "https://raw.githubusercontent.com/FadeMind/hosts.extras/master/add.Risk/hosts"
                "https://phishing.army/download/phishing_army_blocklist_extended.txt"
                "https://gitlab.com/quidsup/notrack-blocklists/raw/master/notrack-malware.txt"
                "https://v.firebog.net/hosts/RPiList-Malware.txt"
                "https://raw.githubusercontent.com/Spam404/lists/master/main-blacklist.txt"
                "https://raw.githubusercontent.com/AssoEchap/stalkerware-indicators/master/generated/hosts"
                "https://urlhaus.abuse.ch/downloads/hostfile/"
                "https://lists.cyberhost.uk/malware.txt"
              ];
              adult = [
                "https://raw.githubusercontent.com/chadmayfield/my-pihole-blocklists/master/lists/pi_blocklist_porn_top1m.list"
                "https://v.firebog.net/hosts/Prigent-Adult.txt"
              ];
              doh = [
                "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/wildcard/doh-onlydomains.txt"
              ];
            };
            description = "Blocky denylist groups (name -> list of URLs).";
          };

          allowlists = lib.mkOption {
            type = lib.types.attrsOf (lib.types.listOf lib.types.str);
            default = {
              ads = [
                "https://raw.githubusercontent.com/anudeepND/whitelist/refs/heads/master/domains/whitelist.txt"
              ];
            };
            description = "Blocky allowlist groups (name -> list of URLs).";
          };

          # New: client groups mapping (CIDR -> list of group names)
          clientGroupsBlock = lib.mkOption {
            type = lib.types.attrsOf (lib.types.listOf lib.types.str);
            default = {
              default = ["suspicious" "ads" "tracking" "malicious" "doh"];
              "10.0.70.1/24" = ["suspicious" "ads" "tracking" "malicious" "adult" "doh"];
              "10.0.200.1/24" = ["suspicious" "ads" "tracking" "malicious" "adult" "doh"];
            };
            description = "Blocky clientGroupsBlock mapping (client CIDR/name -> denylist group names).";
          };

          unbound = {
            enable = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Whether to enable Unbound as a recursive DNS resolver upstream.";
            };

            # Identity blocky holds the account its Unbound upstream runs as.
            userId = registry.option lib.types.ints.u16;

            groupId = registry.option lib.types.ints.u16;

            port = registry.option lib.types.port;

            localDomain = lib.mkOption {
              type = lib.types.str;
              default = config.networking.domain;
              description = "Local domain for Unbound private address resolution.";
            };
          };
        };
      };
    };
  };

  # Defined wherever the module is imported, enabled or not: the Registry-backed
  # options have no default, and lib/registry-option-check.nix judges the options of
  # a disabled service too.
  config = {
    homelab = {
      services = {
        blocky = {
          # At option-default priority, so a host may still name the addresses to
          # bind on the table's port.
          dnsListen = lib.mkOptionDefault [registry.entry.ports.dns.number];

          metrics.listenPort = registry.entry.ports.metrics.number;

          unbound = {
            port = registry.entry.ports.unbound.number;
            userId = registry.entry.uid.number;
            groupId = registry.gid;
          };
        };
      };
    };
  };
}
