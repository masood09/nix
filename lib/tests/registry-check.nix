# Fixture tests for lib/registry-check.nix. Run by `just preflight` through the
# registry-table flake check. runTests skips any attribute whose name does not
# start with "test".
{lib}: let
  # A stand-in for NixOS's `config.ids`, so no fixture depends on a nixpkgs pin.
  ids = {
    uids = {transmission = 70;};
    gids = {
      transmission = 70;
      users = 100;
    };
  };

  registry = import ../registry-check.nix {
    inherit lib ids;
    tableFile = "fixture.nix";
  };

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

  table = parts:
    {
      inherit blocks;
      identities = {};
      dynamicRange = {
        from = 400;
        to = 999;
      };
      exceptions = {};
    }
    // parts;

  port = number: origin: {
    inherit number origin;
    protocols = ["tcp"];
  };

  portRange = from: to: origin: {
    range = {inherit from to;};
    protocols = ["udp"];
    inherit origin;
  };

  id = number: origin: {inherit number origin;};

  droppedPin = identity: intended: {
    kind = "droppedPin";
    inherit identity intended;
    observed = {};
    reason = "fixture";
    tracking = "fixture";
  };

  reservedId = identity: number: reservedFor: {
    kind = "reservedId";
    inherit identity number reservedFor;
    reason = "fixture";
    tracking = "fixture";
  };

  collision = space: number: identities: {
    kind = "collision";
    inherit space number identities;
    reason = "fixture";
    tracking = "fixture";
  };

  # Everything but the prose, which has its own test.
  failuresOf = parts: map (f: removeAttrs f ["message"]) (registry.check (table parts));

  numbersAndClaimants = parts: map (f: {inherit (f) number claimants;}) (failuresOf parts);
  kindsAndClaimants = parts: map (f: {inherit (f) kind claimants;}) (failuresOf parts);

  problems = parts: map (f: "${lib.head f.claimants}: ${f.problem}") (failuresOf parts);

  malformed = space: number: claimant: problem: blockNames: nextFree: {
    kind = "malformed";
    inherit space number problem nextFree;
    claimants = [claimant];
    blocks = blockNames;
    tableFile = "fixture.nix";
  };
in
  lib.runTests {
    testPortCollision = {
      expr = failuresOf {
        identities = {
          alpha = {ports = {http = port 8900 "assigned";};};
          bravo = {ports = {metrics = port 8900 "assigned";};};
        };
      };
      expected = [
        {
          kind = "collision";
          space = "ports";
          number = 8900;
          claimants = ["alpha.ports.http" "bravo.ports.metrics"];
          blocks = ["appPorts"];
          nextFree = {appPorts = 8901;};
          tableFile = "fixture.nix";
        }
      ];
    };

    testSameNumberInBothSpaces = {
      expr = failuresOf {
        identities = {
          alpha = {uid = id 3000 "upstream";};
          bravo = {ports = {http = port 3000 "upstream";};};
        };
      };
      expected = [];
    };

    # prowlarr's shape: both halves of the split are taken.
    testUpstreamSplitTakesBothNumbers = {
      expr = numbersAndClaimants {
        identities = {
          alpha = {
            uid = id 293 "upstream";
            gid = id 287 "upstream";
          };
          bravo = {uid = id 287 "upstream";};
          charlie = {uid = id 293 "upstream";};
        };
      };
      expected = [
        {
          number = 287;
          claimants = ["alpha.gid" "bravo.uid"];
        }
        {
          number = 293;
          claimants = ["alpha.uid" "charlie.uid"];
        }
      ];
    };

    testGroupOnlyTakesItsNumber = {
      expr = numbersAndClaimants {
        identities = {
          media = {gid = id 169 "upstream";};
          alpha = {uid = id 169 "upstream";};
        };
      };
      expected = [
        {
          number = 169;
          claimants = ["alpha.uid" "media.gid"];
        }
      ];
    };

    testDroppedPinIntendedIsTaken = {
      expr = numbersAndClaimants {
        identities = {alpha = {uid = id 71 "upstream";};};
        exceptions = {bravo-uid = droppedPin "bravo" 71;};
      };
      expected = [
        {
          number = 71;
          claimants = ["alpha.uid" "bravo.intended"];
        }
      ];
    };

    # One failure per run of numbers with the same claimants, not one per number.
    testRangeOverlap = {
      expr = numbersAndClaimants {
        identities = {
          alpha = {ports = {media = portRange 50100 50200 "upstream";};};
          bravo = {ports = {rtc = portRange 50198 50300 "upstream";};};
          charlie = {ports = {http = port 50150 "upstream";};};
        };
      };
      expected = [
        {
          number = 50150;
          claimants = ["alpha.ports.media" "charlie.ports.http"];
        }
        {
          number = "50198-50200";
          claimants = ["alpha.ports.media" "bravo.ports.rtc"];
        }
      ];
    };

    testCollisionCoveredByException = {
      expr = failuresOf {
        identities = {
          alpha = {ports = {http = port 8080 "upstream";};};
          bravo = {ports = {http = port 8080 "upstream";};};
        };
        exceptions = {shared-8080 = collision "ports" 8080 ["bravo" "alpha"];};
      };
      expected = [];
    };

    testExceptionExcusesOnlyItsPair = {
      expr = kindsAndClaimants {
        identities = {
          alpha = {ports = {http = port 8080 "upstream";};};
          bravo = {ports = {http = port 8080 "upstream";};};
          charlie = {ports = {http = port 8080 "upstream";};};
        };
        exceptions = {shared-8080 = collision "ports" 8080 ["alpha" "bravo"];};
      };
      expected = [
        {
          kind = "collision";
          claimants = ["alpha.ports.http" "bravo.ports.http" "charlie.ports.http"];
        }
      ];
    };

    testExceptionDoesNotExcuseASecondClaimByItsOwnIdentity = {
      expr = kindsAndClaimants {
        identities = {
          alpha = {
            ports = {
              http = port 8080 "upstream";
              metrics = port 8080 "upstream";
            };
          };
          bravo = {ports = {http = port 8080 "upstream";};};
        };
        exceptions = {shared-8080 = collision "ports" 8080 ["alpha" "bravo"];};
      };
      expected = [
        {
          kind = "collision";
          claimants = ["alpha.ports.http" "alpha.ports.metrics" "bravo.ports.http"];
        }
      ];
    };

    testStaleExceptionClaimantGone = {
      expr = failuresOf {
        identities = {alpha = {ports = {http = port 8080 "upstream";};};};
        exceptions = {shared-8080 = collision "ports" 8080 ["alpha" "bravo"];};
      };
      expected = [
        {
          kind = "staleException";
          space = "ports";
          number = 8080;
          exception = "shared-8080";
          claimants = ["alpha" "bravo"];
          blocks = [];
          nextFree = {appPorts = 8900;};
          tableFile = "fixture.nix";
        }
      ];
    };

    # Both identities still exist, but one moved off the number.
    testStaleExceptionNumberNoLongerShared = {
      expr = kindsAndClaimants {
        identities = {
          alpha = {ports = {http = port 8080 "upstream";};};
          bravo = {ports = {http = port 8081 "upstream";};};
        };
        exceptions = {shared-8080 = collision "ports" 8080 ["alpha" "bravo"];};
      };
      expected = [
        {
          kind = "staleException";
          claimants = ["alpha" "bravo"];
        }
      ];
    };

    testAssignedOutsideBlock = {
      expr = failuresOf {
        identities = {alpha = {ports = {http = port 9000 "assigned";};};};
      };
      expected = [
        {
          kind = "outsideBlock";
          space = "ports";
          number = 9000;
          claimants = ["alpha.ports.http"];
          blocks = [];
          nextFree = {appPorts = 8900;};
          tableFile = "fixture.nix";
        }
      ];
    };

    # 3000 is inside an ID Block, which does nothing for a port.
    testBlockOfTheOtherSpaceDoesNotCount = {
      expr = kindsAndClaimants {
        identities = {alpha = {ports = {http = port 3000 "assigned";};};};
      };
      expected = [
        {
          kind = "outsideBlock";
          claimants = ["alpha.ports.http"];
        }
      ];
    };

    testAssignedRangeLeavingItsBlock = {
      expr = numbersAndClaimants {
        identities = {alpha = {ports = {media = portRange 8908 8912 "assigned";};};};
      };
      expected = [
        {
          number = "8908-8912";
          claimants = ["alpha.ports.media"];
        }
      ];
    };

    testAssignedGroupOnlyOutsideBlock = {
      expr = kindsAndClaimants {
        identities = {alpha = {gid = id 169 "assigned";};};
        dynamicRange = {
          from = 500;
          to = 999;
        };
      };
      expected = [
        {
          kind = "outsideBlock";
          claimants = ["alpha.gid"];
        }
      ];
    };

    # The Block covers the number, so only the Dynamic range is at fault.
    testAssignedInDynamicRange = {
      expr = kindsAndClaimants {
        blocks = {
          low = {
            space = "ids";
            from = 100;
            to = 1999;
            description = "Fixture";
          };
        };
        identities = {alpha = {uid = id 400 "assigned";};};
      };
      expected = [
        {
          kind = "dynamicRange";
          claimants = ["alpha.uid"];
        }
      ];
    };

    # The Dynamic range closes IDs only.
    testUpstreamInDynamicRangeAndPortThereAllowed = {
      expr = failuresOf {
        blocks = {
          lowPorts = {
            space = "ports";
            from = 400;
            to = 499;
            description = "Fixture";
          };
        };
        identities = {
          alpha = {uid = id 999 "upstream";};
          bravo = {ports = {http = port 443 "assigned";};};
        };
      };
      expected = [];
    };

    testAssignedUidAndGidDiffer = {
      expr = failuresOf {
        identities = {
          alpha = {
            uid = id 3000 "assigned";
            gid = id 3001 "assigned";
          };
        };
      };
      expected = [
        {
          kind = "uidGidMismatch";
          space = "ids";
          number = 3000;
          gid = 3001;
          claimants = ["alpha.uid" "alpha.gid"];
          blocks = ["serviceIds"];
          nextFree = {serviceIds = 3002;};
          tableFile = "fixture.nix";
        }
      ];
    };

    testRowOnReservedId = {
      expr = failuresOf {
        identities = {alpha = {uid = id 70 "upstream";};};
      };
      expected = [
        {
          kind = "reservedId";
          space = "ids";
          number = 70;
          claimants = ["alpha.uid" "ids.gids.transmission" "ids.uids.transmission"];
          blocks = [];
          nextFree = {serviceIds = 3000;};
          tableFile = "fixture.nix";
        }
      ];
    };

    # A uid takes the same-numbered gid with it, so a gid reservation counts.
    testRowOnIdReservedAsGidOnly = {
      expr = kindsAndClaimants {
        identities = {alpha = {uid = id 100 "upstream";};};
      };
      expected = [
        {
          kind = "reservedId";
          claimants = ["alpha.uid" "ids.gids.users"];
        }
      ];
    };

    testRowOnItsOwnReservedIdAndPortOnReservedNumberAllowed = {
      expr = failuresOf {
        identities = {
          transmission = {uid = id 70 "upstream";};
          alpha = {ports = {http = port 100 "upstream";};};
        };
      };
      expected = [];
    };

    # An exception excuses one identity's claim on a reserved number, for exactly
    # the names NixOS reserves it for.
    testReservedIdExcepted = {
      expr = failuresOf {
        identities = {alpha = {uid = id 70 "upstream";};};
        exceptions = {alpha-uid = reservedId "alpha" 70 ["transmission"];};
      };
      expected = [];
    };

    # A new reservation, or a different identity, is not excused.
    testReservedIdExceptionOnOtherNamesDoesNotExcuse = {
      expr = kindsAndClaimants {
        identities = {alpha = {uid = id 70 "upstream";};};
        exceptions = {alpha-uid = reservedId "alpha" 70 ["terraria"];};
      };
      expected = [
        {
          kind = "reservedId";
          claimants = ["alpha.uid" "ids.gids.transmission" "ids.uids.transmission"];
        }
        {
          kind = "staleReservedId";
          claimants = ["alpha.uid"];
        }
      ];
    };

    testReservedIdExceptionForAnotherIdentityDoesNotExcuse = {
      expr = map (f: f.kind) (failuresOf {
        identities = {bravo = {uid = id 70 "upstream";};};
        exceptions = {alpha-uid = reservedId "alpha" 70 ["transmission"];};
      });
      expected = ["reservedId" "staleReservedId"];
    };

    # Once the identity stops claiming the number, the exception is stale.
    testReservedIdExceptionGoesStale = {
      expr = kindsAndClaimants {
        identities = {alpha = {uid = id 3000 "assigned";};};
        exceptions = {alpha-uid = reservedId "alpha" 70 ["transmission"];};
      };
      expected = [
        {
          kind = "staleReservedId";
          claimants = ["alpha.uid"];
        }
      ];
    };

    # nixflix intends numbers NixOS reserves for others (70, 253). The pin never
    # lands, so it takes the number without being a row.
    testDroppedPinOnReservedIdAllowed = {
      expr = failuresOf {
        exceptions = {alpha-uid = droppedPin "alpha" 70;};
      };
      expected = [];
    };

    # 8900 is assigned, 8901 an upstream default inside the Block, 8902-8903 an
    # upstream range.
    testNextFreeSkipsUpstreamNumbersInABlock = {
      expr = registry.nextFree (table {
        identities = {
          alpha = {ports = {http = port 8900 "assigned";};};
          bravo = {
            ports = {
              http = port 8901 "upstream";
              media = portRange 8902 8903 "upstream";
            };
          };
          charlie = {uid = id 3000 "assigned";};
          delta = {
            uid = id 293 "upstream";
            gid = id 3001 "upstream";
          };
        };
        exceptions = {echo-uid = droppedPin "echo" 3002;};
      });
      expected = {
        appPorts = 8904;
        serviceIds = 3003;
      };
    };

    # A suggestion the check would reject is no use.
    testNextFreeSkipsReservedAndDynamicIds = {
      expr = registry.nextFree (table {
        blocks = {
          low = {
            space = "ids";
            from = 70;
            to = 79;
            description = "Fixture";
          };
          straddling = {
            space = "ids";
            from = 998;
            to = 1009;
            description = "Fixture";
          };
        };
      });
      expected = {
        low = 71;
        straddling = 1000;
      };
    };

    testNextFreeOfAFullBlock = {
      expr = registry.nextFree (table {
        blocks = {
          one = {
            space = "ports";
            from = 8900;
            to = 8900;
            description = "Fixture";
          };
        };
        identities = {alpha = {ports = {http = port 8900 "assigned";};};};
      });
      expected = {one = null;};
    };

    testPortWithNumberAndRange = {
      expr = failuresOf {
        identities = {
          alpha = {
            ports = {
              http =
                port 8900 "assigned"
                // {
                  range = {
                    from = 8901;
                    to = 8902;
                  };
                };
            };
          };
        };
      };
      expected = [(malformed "ports" 8900 "alpha.ports.http" "has both number and range" ["appPorts"] {appPorts = 8903;})];
    };

    testPortWithNeitherNumberNorRange = {
      expr = problems {
        identities = {alpha = {ports = {http = {origin = "assigned";};};};};
      };
      expected = ["alpha.ports.http: has neither number nor range"];
    };

    testBackwardsRange = {
      expr = problems {
        identities = {alpha = {ports = {media = portRange 8905 8901 "assigned";};};};
      };
      expected = ["alpha.ports.media: range ends before it starts"];
    };

    # A typo must not quietly switch the Block rules off.
    testUnknownOrigin = {
      expr = problems {
        identities = {
          alpha = {ports = {http = port 9000 "asigned";};};
          bravo = {uid = {number = 3000;};};
        };
      };
      expected = [
        "alpha.ports.http: origin must be \"assigned\" or \"upstream\""
        "bravo.uid: origin must be \"assigned\" or \"upstream\""
      ];
    };

    testIdWithoutNumber = {
      expr = problems {
        identities = {alpha = {gid = {origin = "upstream";};};};
      };
      expected = ["alpha.gid: has no number"];
    };

    # An `assigned` uid already means that gid.
    testRedundantGid = {
      expr = failuresOf {
        identities = {
          alpha = {
            uid = id 3000 "assigned";
            gid = id 3000 "assigned";
          };
        };
      };
      expected = [(malformed "ids" 3000 "alpha.gid" "a gid beside a uid is only for an upstream split" ["serviceIds"] {serviceIds = 3001;})];
    };

    # A misspelled key would otherwise claim nothing at all.
    testUnknownIdentityKey = {
      expr = problems {
        identities = {alpha = {port = {http = port 8900 "assigned";};};};
      };
      expected = ["alpha.port: unknown key; an identity holds ports, uid and gid"];
    };

    testUnknownExceptionKind = {
      expr = problems {
        exceptions = {oops = {kind = "colision";};};
      };
      expected = ["exceptions.oops: kind must be \"collision\", \"droppedPin\" or \"reservedId\""];
    };

    testAllFailuresReportedTogether = {
      expr = map (f: f.kind) (failuresOf {
        identities = {
          alpha = {ports = {http = port 8900 "assigned";};};
          bravo = {ports = {http = port 8900 "assigned";};};
          charlie = {ports = {http = port 9000 "assigned";};};
          delta = {uid = id 100 "upstream";};
          echo = {ports = {http = {origin = "assigned";};};};
        };
        exceptions = {gone = collision "ports" 8905 ["foxtrot" "golf"];};
      });
      expected = ["malformed" "collision" "outsideBlock" "reservedId" "staleException"];
    };

    testMessageNamesEverything = {
      expr = map (f: f.message) (registry.check (table {
        identities = {
          alpha = {ports = {http = port 8900 "assigned";};};
          bravo = {ports = {http = port 8900 "assigned";};};
        };
      }));
      expected = ["fixture.nix: 8900 (ports) is claimed more than once. Claimed by: alpha.ports.http, bravo.ports.http. Block: appPorts (next free 8901)."];
    };

    testMessageOutsideEveryBlock = {
      expr = map (f: f.message) (registry.check (table {
        identities = {alpha = {ports = {http = port 9000 "assigned";};};};
      }));
      expected = ["fixture.nix: 9000 (ports) is assigned but not inside any ports Block. Claimed by: alpha.ports.http. Block: none; ports Blocks: appPorts (next free 8900)."];
    };

    testUpstreamUidGidSplitAllowed = {
      expr = failuresOf {
        identities = {
          alpha = {
            uid = id 293 "upstream";
            gid = id 287 "upstream";
          };
        };
      };
      expected = [];
    };

    # Each of these once stopped the evaluation, hiding every other failure.
    testValuesOfTheWrongShape = {
      expr = problems {
        identities = {
          alpha = {ports = {http = port "8900" "assigned";};};
          bravo = {
            ports = {
              media = {
                range = {from = 8901;};
                origin = "assigned";
              };
            };
          };
          charlie = {uid = id "3000" "assigned";};
          delta = {uid = 3001;};
          echo = {ports = {http = 8902;};};
        };
      };
      expected = [
        "alpha.ports.http: number must be an integer"
        "bravo.ports.media: range needs an integer from and to"
        "charlie.uid: number must be an integer"
        "delta.uid: has no number"
        "echo.ports.http: has neither number nor range"
      ];
    };

    testIncompleteExceptions = {
      expr = problems {
        exceptions = {
          a-no-space = removeAttrs (collision "ports" 8900 ["alpha" "bravo"]) ["space"];
          b-no-number = removeAttrs (collision "ports" 8900 ["alpha" "bravo"]) ["number"];
          c-no-identities = removeAttrs (collision "ports" 8900 ["alpha" "bravo"]) ["identities"];
          d-same-identity-twice = collision "ports" 8900 ["alpha" "alpha"];
          e-no-identity = removeAttrs (droppedPin "alpha" 71) ["identity"];
          f-no-intended = removeAttrs (droppedPin "alpha" 71) ["intended"];
        };
      };
      expected = [
        "exceptions.a-no-space: space must be \"ports\" or \"ids\""
        "exceptions.b-no-number: number must be an integer"
        "exceptions.c-no-identities: identities must name at least two different identities"
        "exceptions.d-same-identity-twice: identities must name at least two different identities"
        "exceptions.e-no-identity: identity must be a name"
        "exceptions.f-no-intended: intended must be an integer"
      ];
    };

    testOneIdentityCannotExcuseItself = {
      expr = map (f: f.kind) (failuresOf {
        identities = {
          alpha = {
            ports = {
              http = port 8080 "upstream";
              metrics = port 8080 "upstream";
            };
          };
        };
        exceptions = {shared-8080 = collision "ports" 8080 ["alpha" "alpha"];};
      });
      expected = ["malformed" "collision"];
    };

    testMalformedBlocks = {
      expr = problems {
        blocks = {
          a-no-space = {
            from = 1;
            to = 2;
          };
          b-no-end = {
            space = "ports";
            from = 1;
          };
          c-backwards = {
            space = "ports";
            from = 2;
            to = 1;
          };
        };
        identities = {alpha = {uid = id 3000 "upstream";};};
      };
      expected = [
        "blocks.a-no-space: space must be \"ports\" or \"ids\""
        "blocks.b-no-end: needs an integer from and to"
        "blocks.c-backwards: range ends before it starts"
      ];
    };

    # A shape mistake must not hide a collision, or free the number up.
    testMalformedEntriesStillTakeTheirNumbers = {
      expr = numbersAndClaimants {
        identities = {
          alpha = {ports = {http = port 8900 "asigned";};};
          bravo = {ports = {http = port 8900 "assigned";};};
        };
      };
      expected = [
        {
          number = 8900;
          claimants = ["alpha.ports.http"];
        }
        {
          number = 8900;
          claimants = ["alpha.ports.http" "bravo.ports.http"];
        }
      ];
    };

    # A broken dropped pin must not free the number it intends.
    testBrokenDroppedPinStillTakesItsNumber = {
      expr = numbersAndClaimants {
        identities = {alpha = {uid = id 3000 "assigned";};};
        exceptions = {
          no-identity = removeAttrs (droppedPin "bravo" 3000) ["identity"];
        };
      };
      expected = [
        {
          number = 3000;
          claimants = ["exceptions.no-identity"];
        }
        {
          number = 3000;
          claimants = ["alpha.uid" "exceptions.no-identity.intended"];
        }
      ];
    };

    testNextFreeSkipsNumbersOfBrokenEntries = {
      expr = registry.nextFree (table {
        identities = {
          # Backwards, then half written.
          alpha = {ports = {media = portRange 8901 8900 "assigned";};};
          bravo = {
            ports = {
              media = {
                range = {from = 8902;};
                origin = "assigned";
              };
            };
          };
        };
        exceptions = {
          misspelled = droppedPin "charlie" 3000 // {kind = "droppedpin";};
          unexplained = removeAttrs (droppedPin "delta" 3001) ["reason"];
        };
      });
      expected = {
        appPorts = 8903;
        serviceIds = 3002;
      };
    };

    testDynamicRangeShape = {
      expr = map (dynamicRange:
        problems {
          inherit dynamicRange;
          identities = {alpha = {uid = id 3000 "assigned";};};
        }) [
        {
          from = 999;
          to = 400;
        }
        {from = 400;}
        400
      ];
      expected = [
        ["dynamicRange: range ends before it starts"]
        ["dynamicRange: needs an integer from and to"]
        ["dynamicRange: needs an integer from and to"]
      ];
    };

    testIdentityAndPortsOfTheWrongShape = {
      expr = problems {
        identities = {
          alpha = 3000;
          bravo = {ports = [{number = 8900;}];};
        };
      };
      expected = [
        "alpha: must be a set"
        "bravo.ports: must be a set"
      ];
    };

    testSectionsOfTheWrongShape = {
      expr = problems {
        identities = [];
        blocks = 1;
        exceptions = "none";
      };
      expected = [
        "identities: must be a set"
        "blocks: must be a set"
        "exceptions: must be a set"
      ];
    };

    testMissingSection = {
      expr = map (f: f.claimants) (registry.check (removeAttrs (table {}) ["dynamicRange" "exceptions"]));
      expected = [["exceptions"] ["dynamicRange"]];
    };

    testExceptionIdentitiesMustBeNames = {
      expr = problems {
        exceptions = {mixed = collision "ports" 8900 ["alpha" 3];};
      };
      expected = ["exceptions.mixed: identities must name at least two different identities"];
    };

    # The coverage check will read these.
    testProtocols = {
      expr = problems {
        identities = {
          alpha = {ports = {http = removeAttrs (port 8900 "assigned") ["protocols"];};};
          bravo = {ports = {http = port 8901 "assigned" // {protocols = [];};};};
          charlie = {ports = {http = port 8902 "assigned" // {protocols = ["tpc"];};};};
          delta = {ports = {http = port 8903 "assigned" // {protocols = "tcp";};};};
          echo = {ports = {dns = port 8904 "assigned" // {protocols = ["tcp" "udp"];};};};
        };
      };
      expected = map (name: "${name}.ports.http: protocols must list \"tcp\", \"udp\" or both") ["alpha" "bravo" "charlie" "delta"];
    };

    testExceptionsNeedTheirDetails = {
      expr = problems {
        exceptions = {
          a = removeAttrs (collision "ports" 8900 ["alpha" "bravo"]) ["reason"];
          b = collision "ports" 8900 ["alpha" "bravo"] // {tracking = "";};
          c = removeAttrs (droppedPin "charlie" 71) ["observed"];
          d = removeAttrs (droppedPin "delta" 72) ["tracking"];
        };
      };
      expected = [
        "exceptions.a: reason must be a non-empty string"
        "exceptions.b: tracking must be a non-empty string"
        "exceptions.c: observed must be a set of notes by host"
        "exceptions.d: tracking must be a non-empty string"
      ];
    };

    testUnexplainedExceptionExcusesNothing = {
      expr = map (f: f.kind) (failuresOf {
        identities = {
          alpha = {ports = {http = port 8080 "upstream";};};
          bravo = {ports = {http = port 8080 "upstream";};};
        };
        exceptions = {shared-8080 = removeAttrs (collision "ports" 8080 ["alpha" "bravo"]) ["reason"];};
      });
      expected = ["malformed" "collision"];
    };

    testBrokenExceptionNamesItsNumberAndIdentities = {
      expr = failuresOf {
        exceptions = {shared = removeAttrs (collision "ports" 8900 ["alpha" "bravo"]) ["reason"];};
      };
      expected = [
        {
          kind = "malformed";
          space = "ports";
          number = 8900;
          problem = "reason must be a non-empty string";
          claimants = ["exceptions.shared" "alpha" "bravo"];
          blocks = ["appPorts"];
          nextFree = {appPorts = 8900;};
          tableFile = "fixture.nix";
        }
      ];
    };

    testRangeCoveringAWholeBlockNamesIt = {
      expr = map (f: f.blocks) (failuresOf {
        identities = {alpha = {ports = {media = portRange 8890 8920 "assigned";};};};
      });
      expected = [["appPorts"]];
    };

    testClaimantIndex = {
      expr = registry.claimants (table {
        identities = {
          alpha = {
            ports = {media = portRange 8901 8902 "assigned";};
            uid = id 3000 "assigned";
          };
          bravo = {ports = {http = port 8901 "assigned";};};
        };
        exceptions = {charlie-uid = droppedPin "charlie" 71;};
      });
      expected = {
        ports = {
          "8901" = ["alpha.ports.media" "bravo.ports.http"];
          "8902" = ["alpha.ports.media"];
        };
        ids = {
          "71" = ["charlie.intended"];
          "3000" = ["alpha.uid"];
        };
      };
    };
  }
