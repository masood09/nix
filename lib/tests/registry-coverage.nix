# Fixture tests for lib/registry-coverage.nix, over hand-built host facts.
{lib}: let
  coverage = import ../registry-coverage.nix {
    inherit lib;
    tableFile = "fixture.nix";
  };

  port = number: protocols: {
    inherit number protocols;
    origin = "upstream";
  };

  portRange = from: to: protocols: {
    range = {inherit from to;};
    inherit protocols;
    origin = "upstream";
  };

  id = number: {
    inherit number;
    origin = "upstream";
  };

  table = {
    blocks = {
      appPorts = {
        space = "ports";
        from = 8900;
        to = 8909;
        description = "App ports";
      };
      serviceIds = {
        space = "ids";
        from = 3000;
        to = 3009;
        description = "Service users";
      };
    };
    dynamicRange = {
      from = 400;
      to = 999;
    };
    identities = {
      alpha = {
        ports = {
          http = port 8900 ["tcp"];
          media = portRange 50100 50200 ["udp"];
        };
        uid = id 3000;
      };
    };
    exceptions = {};
  };

  nixflixTable =
    table
    // {
      identities =
        table.identities
        // {
          jellyfin = {uid = id 146;};
          media = {gid = id 169;};
          prowlarr = {
            uid = id 293;
            gid = id 287;
          };
          alpha = table.identities.alpha // {uid = id 3000 // {origin = "assigned";};};
        };
      exceptions = {
        qbittorrent-uid = {
          kind = "droppedPin";
          identity = "qbittorrent";
          intended = 70;
          observed = {};
          reason = "fixture";
          tracking = "fixture";
        };
      };
    };

  noFirewall = {
    allowedTCPPorts = [];
    allowedUDPPorts = [];
    allowedTCPPortRanges = [];
    allowedUDPPortRanges = [];
  };

  host = parts:
    {
      host = "box";
      firewall = noFirewall // {interfaces = {};};
      containers = {};
      vpnNamespaces = {};
      users = {};
      groups = {};
      ids = {
        uids = {
          sshd = 2;
          nixbld = 30000;
        };
        gids = {nixbld = 30000;};
      };
      nixflix = null;
    }
    // parts;

  opened = lists: host {firewall = noFirewall // {interfaces = {};} // lists;};

  # Everything but the prose, which has its own test.
  failuresOf = table: facts: map (f: removeAttrs f ["message"]) (coverage.check table facts);

  # What most tests care about: which option bound which number, and the fault.
  summaryOf = table: facts: map (f: {inherit (f) kind number optionPath;}) (coverage.check table facts);

  span = from: to: {inherit from to;};

  mapping = from: to: protocol: {inherit from to protocol;};

  fault = kind: number: optionPath: {inherit kind number optionPath;};
in
  lib.runTests {
    testUnheldGlobalPort = {
      expr = failuresOf table (opened {allowedTCPPorts = [8900 8905];});
      expected = [
        {
          kind = "unheld";
          host = "box";
          optionPath = "networking.firewall.allowedTCPPorts";
          space = "ports";
          number = 8905;
          claimants = [];
          blocks = ["appPorts"];
          nextFree = {appPorts = 8901;};
          tableFile = "fixture.nix";
        }
      ];
    };

    testUnheldPerInterfacePortNamesTheInterface = {
      expr = summaryOf table (host {firewall = noFirewall // {interfaces = {tailscale0 = noFirewall // {allowedUDPPorts = [9999];};};};});
      expected = [(fault "unheld" 9999 "networking.firewall.interfaces.tailscale0.allowedUDPPorts")];
    };

    testRangeInsideOneAllocationAndPortInsideARangeAllowed = {
      expr = failuresOf table (opened {
        allowedUDPPorts = [50150];
        allowedUDPPortRanges = [(span 50100 50200) (span 50110 50120)];
      });
      expected = [];
    };

    testRangePartlyOverlappingAnAllocation = {
      expr = summaryOf table (opened {allowedUDPPortRanges = [(span 50190 50210)];});
      expected = [(fault "unheld" "50190-50210" "networking.firewall.allowedUDPPortRanges")];
    };

    # Two numbers held one by one do not make a held range.
    testRangeAcrossSeparateAllocations = {
      expr = summaryOf (table
        // {
          identities = {
            alpha = {ports = {http = port 8900 ["tcp"];};};
            bravo = {ports = {http = port 8901 ["tcp"];};};
          };
        })
      (opened {allowedTCPPortRanges = [(span 8900 8901)];});
      expected = [(fault "unheld" "8900-8901" "networking.firewall.allowedTCPPortRanges")];
    };

    testOneNumberRangeHeldByASinglePort = {
      expr = failuresOf table (opened {allowedTCPPortRanges = [(span 8900 8900)];});
      expected = [];
    };

    testProtocolTheAllocationDoesNotList = {
      expr = failuresOf table (opened {allowedUDPPorts = [8900];});
      expected = [
        {
          kind = "protocol";
          protocol = "udp";
          host = "box";
          optionPath = "networking.firewall.allowedUDPPorts";
          space = "ports";
          number = 8900;
          claimants = ["alpha.ports.http"];
          blocks = ["appPorts"];
          nextFree = {appPorts = 8901;};
          tableFile = "fixture.nix";
        }
      ];
    };

    # One number two identities share: either may list the protocol.
    testProtocolListedByEitherHolderAllowed = {
      expr = failuresOf (table
        // {
          identities = {
            alpha = {ports = {dns = port 5353 ["tcp"];};};
            bravo = {ports = {mdns = port 5353 ["udp"];};};
          };
        })
      (opened {allowedUDPPorts = [5353];});
      expected = [];
    };

    # The same module setting can arrive twice.
    testRepeatedBindingReportedOnce = {
      expr = summaryOf table (opened {allowedTCPPorts = [9999 9999];});
      expected = [(fault "unheld" 9999 "networking.firewall.allowedTCPPorts")];
    };

    testContainerHostPorts = {
      expr = summaryOf table (host {
        containers = {
          web = {
            ports = [
              "127.0.0.1:8905:80"
              "8906:8900/udp"
              "[::1]:8907:80/tcp"
              # The container port is not the host's.
              "8900:9999"
              # Published on a port podman picks: nothing to hold.
              "80"
              "127.0.0.1::80"
            ];
          };
        };
      });
      expected = map (n: fault "unheld" n "virtualisation.oci-containers.containers.web.ports") [8905 8906 8907];
    };

    testContainerRangeAndProtocol = {
      expr = summaryOf table (host {containers = {web = {ports = ["50100-50110:100-110/udp" "8900:80/udp"];};};});
      expected = [(fault "protocol" 8900 "virtualisation.oci-containers.containers.web.ports")];
    };

    # A form the check cannot read must not pass unseen.
    testContainerPortThatCannotBeRead = {
      expr = summaryOf table (host {containers = {web = {ports = ["\${PORT}:80"];};};});
      expected = [(fault "unreadable" null "virtualisation.oci-containers.containers.web.ports")];
    };

    # `from` is the host's side; `to` is inside the namespace.
    testVpnNamespaceHostPorts = {
      expr = summaryOf table (host {
        vpnNamespaces = {
          wg = {
            portMappings = [
              (mapping 8905 8900 "tcp")
              (mapping 8900 9999 "both")
            ];
          };
        };
      });
      expected = [
        (fault "unheld" 8905 "vpnNamespaces.wg.portMappings")
        (fault "protocol" 8900 "vpnNamespaces.wg.portMappings")
      ];
    };

    testIdsHeldOrExplainedByNixos = {
      expr = failuresOf table (host {
        users = {
          alpha = {uid = 3000;};
          # NixOS's own number for this name.
          sshd = {uid = 2;};
          # Auto-allocated at run time: no pin, so nothing to hold.
          nscd = {uid = null;};
          # NixOS's build users.
          nixbld1 = {uid = 30001;};
          nixbld32 = {uid = 31000;};
        };
        groups = {
          nixbld = {gid = 30000;};
          # A uid and its gid are one number, whatever the group is called.
          sharers = {gid = 3000;};
          dynamic = {gid = null;};
        };
      });
      expected = [];
    };

    testUnheldUidAndGid = {
      expr = failuresOf table (host {users = {bob = {uid = 3005;};};});
      expected = [
        {
          kind = "unheld";
          host = "box";
          optionPath = "users.users.bob.uid";
          space = "ids";
          number = 3005;
          claimants = [];
          blocks = ["serviceIds"];
          nextFree = {serviceIds = 3001;};
          tableFile = "fixture.nix";
        }
      ];
    };

    # NixOS's number counts only for the name it reserves it for.
    testNixosNumberUnderAnotherName = {
      expr = summaryOf table (host {
        users = {intruder = {uid = 2;};};
        groups = {
          intruder = {gid = 30000;};
          other = {gid = 31001;};
        };
      });
      expected = [
        (fault "unheld" 2 "users.users.intruder.uid")
        (fault "unheld" 30000 "users.groups.intruder.gid")
        (fault "unheld" 31001 "users.groups.other.gid")
      ];
    };

    testNixflixPinThatDiffersFromItsRow = {
      expr = failuresOf nixflixTable (host {
        nixflix = {
          uids = {prowlarr = 294;};
          gids = {prowlarr = 287;};
        };
      });
      expected = [
        {
          kind = "nixflixDrift";
          host = "box";
          optionPath = "nixflix.globals.uids.prowlarr";
          space = "ids";
          number = 294;
          row = 293;
          claimants = ["prowlarr.uid"];
          blocks = [];
          nextFree = {serviceIds = 3001;};
          tableFile = "fixture.nix";
        }
      ];
    };

    # An `upstream` row with no gid means its uid's number.
    testNixflixGidAndDroppedPinDrift = {
      expr = summaryOf nixflixTable (host {
        nixflix = {
          uids = {qbittorrent = 71;};
          gids = {
            jellyfin = 147;
            media = 170;
            prowlarr = 288;
          };
        };
      });
      expected = [
        (fault "nixflixDrift" 147 "nixflix.globals.gids.jellyfin")
        (fault "nixflixDrift" 170 "nixflix.globals.gids.media")
        (fault "nixflixDrift" 288 "nixflix.globals.gids.prowlarr")
        (fault "nixflixDrift" 71 "nixflix.globals.uids.qbittorrent")
      ];
    };

    # nixflix names far more than it enables, and an `assigned` number is the
    # repo's own choice, whatever nixflix would have used.
    testNixflixMatchesAndUnlistedNamesAllowed = {
      expr = failuresOf nixflixTable (host {
        nixflix = {
          uids = {
            alpha = 999;
            bazarr = 232;
            jellyfin = 146;
            prowlarr = 293;
            qbittorrent = 70;
          };
          gids = {
            autobrr = 188;
            jellyfin = 146;
            media = 169;
            prowlarr = 287;
          };
        };
      });
      expected = [];
    };

    testDroppedPinStillDropped = {
      expr = failuresOf nixflixTable (host {
        users = {qbittorrent = {uid = null;};};
        groups = {qbittorrent = {gid = null;};};
      });
      expected = [];
    };

    # Upstream fixing its pin would renumber the user with no chown. That is the
    # one thing to say about it, not also that the number is unheld.
    testDroppedPinThatEvaluatesAgain = {
      expr = failuresOf nixflixTable (host {users = {qbittorrent = {uid = 70;};};});
      expected = [
        {
          kind = "pinRestored";
          host = "box";
          optionPath = "users.users.qbittorrent.uid";
          space = "ids";
          number = 70;
          exception = "qbittorrent-uid";
          claimants = ["exceptions.qbittorrent-uid"];
          blocks = [];
          nextFree = {serviceIds = 3001;};
          tableFile = "fixture.nix";
        }
      ];
    };

    testDroppedPinGroupThatEvaluatesAgain = {
      expr = summaryOf nixflixTable (host {groups = {qbittorrent = {gid = 3000;};};});
      expected = [(fault "pinRestored" 3000 "users.groups.qbittorrent.gid")];
    };

    testAllCoverageFailuresReportedTogether = {
      expr = map (f: f.kind) (coverage.check nixflixTable (host {
        firewall =
          noFirewall
          // {
            interfaces = {};
            allowedTCPPorts = [9999 50100];
          };
        users = {
          bob = {uid = 3005;};
          qbittorrent = {uid = 70;};
        };
        nixflix = {
          uids = {prowlarr = 294;};
          gids = {};
        };
      }));
      expected = ["unheld" "protocol" "unheld" "pinRestored" "nixflixDrift"];
    };

    testUnheldMessageNamesEverything = {
      expr = map (f: f.message) (coverage.check table (opened {allowedTCPPorts = [8905];}));
      expected = ["fixture.nix: box: 8905 (ports), from networking.firewall.allowedTCPPorts, is held by no Allocation. Block: appPorts (next free 8901). Fix: add an Allocation to fixture.nix, with a named exception if it must share a number."];
    };

    testProtocolMessageNamesItsHolders = {
      expr = map (f: f.message) (coverage.check table (opened {allowedUDPPorts = [8900];}));
      expected = ["fixture.nix: box: 8900 (ports), from networking.firewall.allowedUDPPorts, is opened for udp, which its Allocation does not list. Claimed by: alpha.ports.http. Block: appPorts (next free 8901). Fix: add udp to the Allocation's protocols in fixture.nix, or stop opening it."];
    };

    # With no number, the mapping is all that says which one is meant.
    testUnreadableMappingIsQuoted = {
      expr = map (f: f.message) (coverage.check table (host {containers = {web = {ports = ["web:80"];};};}));
      expected = ["fixture.nix: box: an entry, from virtualisation.oci-containers.containers.web.ports, is a port mapping this check cannot read: web:80. Block: none; ports Blocks: appPorts (next free 8901). Fix: write it as [ip:]host:container[/protocol]."];
    };

    testRangePartlyOverlappingNamesWhatItOverlaps = {
      expr = map (f: f.claimants) (coverage.check table (opened {allowedUDPPortRanges = [(span 50190 50210)];}));
      expected = [["alpha.ports.media"]];
    };

    testBothProtocolsUnheldReportedOnce = {
      expr = summaryOf table (host {vpnNamespaces = {wg = {portMappings = [(mapping 9999 80 "both")];};};});
      expected = [(fault "unheld" 9999 "vpnNamespaces.wg.portMappings")];
    };

    # Must not stop the evaluation, which would hide every other failure.
    testContainerPortWithALeadingZero = {
      expr = summaryOf table (host {containers = {web = {ports = ["08905:80"];};};});
      expected = [(fault "unheld" 8905 "virtualisation.oci-containers.containers.web.ports")];
    };

    # The build range excuses the build users, not whoever is numbered in it.
    testBuildRangeUnderAnotherName = {
      expr = summaryOf table (host {users = {intruder = {uid = 30500;};};});
      expected = [(fault "unheld" 30500 "users.users.intruder.uid")];
    };

    testFleetWithNothingToReport = {
      expr = coverage.fleet table [(host {}) (host {host = "crate";})];
      expected = null;
    };

    testFleetReportsEveryHostsFailures = {
      expr = coverage.fleet table [
        (opened {allowedTCPPorts = [8905];})
        (host {
          host = "crate";
          users = {bob = {uid = 3005;};};
        })
      ];
      expected = ''
        Registry coverage: 2 failure(s) across 2 hosts

        fixture.nix: box: 8905 (ports), from networking.firewall.allowedTCPPorts, is held by no Allocation. Block: appPorts (next free 8901). Fix: add an Allocation to fixture.nix, with a named exception if it must share a number.
        fixture.nix: crate: 3005 (ids), from users.users.bob.uid, is held by no Allocation. Block: serviceIds (next free 3001). Fix: add an Allocation to fixture.nix, with a named exception if it must share a number.
      '';
    };

    # Coverage reads the entries, so a malformed one would stop the evaluation
    # with no word on what is wrong.
    testFleetReportsAMalformedTableInstead = {
      expr = coverage.fleet (table // {identities = {alpha = {ports = {http = removeAttrs (port 8900 ["tcp"]) ["protocols"];};};};}) [(opened {allowedTCPPorts = [8900];})];
      expected = ''
        Registry coverage: not judged, because the table is malformed

        fixture.nix: 8900 (ports) is malformed: protocols must list "tcp", "udp" or both. Claimed by: alpha.ports.http. Block: appPorts (next free 8901).
      '';
    };
  }
