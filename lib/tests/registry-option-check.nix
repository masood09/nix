# Fixture tests for lib/registry-option-check.nix, over hand-built option facts in
# the shape registry-option-facts.nix reads off a host.
{lib}: let
  checker = import ../registry-option-check.nix {
    inherit lib;
    tableFile = "fixture.nix";
  };

  helper = import ../registry-option.nix {inherit lib;};

  port = number: {
    inherit number;
    protocols = ["tcp"];
    origin = "upstream";
  };

  portRange = from: to: {
    range = {inherit from to;};
    protocols = ["udp"];
    origin = "upstream";
  };

  id = number: origin: {inherit number origin;};

  table = {
    identities = {
      # An `assigned` service: its group is its own uid's number.
      alpha = {
        ports = {
          http = port 8900;
          rtc = portRange 50100 50200;
        };
        uid = id 3000 "assigned";
      };
      # An upstream split: its user and group are different numbers.
      bravo = {
        ports = {http = port 8222;};
        uid = id 293 "upstream";
        gid = id 287 "upstream";
      };
      # A group no user owns.
      media = {gid = id 169 "upstream";};
    };
    blocks = {};
    dynamicRange = {
      from = 400;
      to = 999;
    };
    exceptions = {};
  };

  # One host's view of one option. Right unless a test says otherwise.
  option = identity: path: value: {
    host = "box";
    inherit path value;
    description = helper.describeIdentity identity;
    readOnly = true;
    hasDefault = false;
  };

  actual = option "alpha" "homelab.services.alpha.listenPort" 8900;

  # Every fault, with the prose kept apart for its own test.
  kindsOf = table: facts: map (f: f.kind) (checker.check table facts);

  # What most tests care about: which option held what, and the fault. An option
  # with nothing to show for its value reports null.
  summaryOf = table: facts:
    map (f: {
      inherit (f) kind host path identity;
      value = f.value or null;
    })
    (checker.check table facts);

  fault = kind: identity: path: value: {
    inherit kind identity path value;
    host = "box";
  };
in
  lib.runTests {
    testAnOptionWrittenTheRightWayPasses = {
      expr = checker.check table [
        actual
        (option "alpha" "homelab.services.alpha.userId" 3000)
        (option "alpha" "homelab.services.alpha.groupId" 3000)
        (option "bravo" "homelab.services.bravo.listenPort" 8222)
        (option "bravo" "homelab.services.bravo.userId" 293)
        (option "bravo" "homelab.services.bravo.groupId" 287)
        (option "media" "homelab.services.alpha.groupId" 169)
      ];
      expected = [];
    };

    # Every Registry-backed option is read-only, or a host could set its own.
    testNotReadOnlyFails = {
      expr = summaryOf table [(actual // {readOnly = false;})];
      expected = [(fault "notReadOnly" "alpha" "homelab.services.alpha.listenPort" null)];
    };

    # Every Registry-backed option declares no default, so one place holds it.
    testDeclaredDefaultFails = {
      expr = summaryOf table [(actual // {hasDefault = true;})];
      expected = [(fault "hasDefault" "alpha" "homelab.services.alpha.listenPort" null)];
    };

    # Both faults on one option are both reported.
    testNotReadOnlyWithADefaultFailsTwice = {
      expr = kindsOf table [
        (actual
          // {
            readOnly = false;
            hasDefault = true;
          })
      ];
      expected = ["notReadOnly" "hasDefault"];
    };

    # A description copied from an identity the table does not have.
    testUnknownIdentityFails = {
      expr = summaryOf table [(option "gamma" "homelab.services.alpha.listenPort" 8900)];
      expected = [(fault "unknownIdentity" "gamma" "homelab.services.alpha.listenPort" null)];
    };

    # The value is judged against the identity the description names, so a module
    # cannot describe one service and take another's number.
    testValueOfAnotherIdentityFails = {
      expr = summaryOf table [actual (option "alpha" "homelab.services.alpha.userId" 8222)];
      expected = [(fault "unheld" "alpha" "homelab.services.alpha.userId" 8222)];
    };

    testAnotherIdentitysOwnNumberIsNotHeldHere = {
      expr = summaryOf table [(option "alpha" "homelab.services.alpha.listenPort" 8223)];
      expected = [(fault "unheld" "alpha" "homelab.services.alpha.listenPort" 8223)];
    };

    # The two Number spaces cannot be crossed: `types.port` is `types.ints.u16`.
    testPortOptionHoldingAnIdFails = {
      expr = summaryOf table [(option "alpha" "homelab.services.alpha.listenPort" 3000)];
      expected = [(fault "crossedSpace" "alpha" "homelab.services.alpha.listenPort" 3000)];
    };

    testIdOptionHoldingAPortFails = {
      expr = summaryOf table [(option "alpha" "homelab.services.alpha.userId" 8900)];
      expected = [(fault "crossedSpace" "alpha" "homelab.services.alpha.userId" 8900)];
    };

    # An `assigned` uid is its own group, which is what the helper's gid derives.
    testGroupNumberOfAnAssignedUidPasses = {
      expr = kindsOf table [(option "alpha" "homelab.services.alpha.groupId" 3000)];
      expected = [];
    };

    # An `upstream` uid says nothing about the group, so the number must come from
    # the identity that owns it, named in the description.
    testGroupNumberOfAnUpstreamUidIsNotGuessed = {
      expr = summaryOf table [(option "bravo" "homelab.services.bravo.groupId" 293)];
      expected = [(fault "wrongHalf" "bravo" "homelab.services.bravo.groupId" 293)];
    };

    # A uid and a gid on different numbers: each option holds its own half.
    testUserAndGroupHalvesOfAnUpstreamSplitDoNotMix = {
      expr = summaryOf table [
        (option "bravo" "homelab.services.bravo.userId" 287)
        (option "bravo" "homelab.services.bravo.groupId" 293)
      ];
      expected = [
        (fault "wrongHalf" "bravo" "homelab.services.bravo.userId" 287)
        (fault "wrongHalf" "bravo" "homelab.services.bravo.groupId" 293)
      ];
    };

    # A borrowed number passes when the description names its owner.
    testBorrowedIdentityPasses = {
      expr = checker.check table [
        (option "media" "homelab.services.arr.groupId" 169)
        (option "bravo" "homelab.services.arr.groupId" 287)
      ];
      expected = [];
    };

    # A port option may hold any number inside the identity's range, including its
    # ends.
    testRangeEndAndInsidePass = {
      expr = kindsOf table [
        (option "alpha" "homelab.services.alpha.rangeStart" 50100)
        (option "alpha" "homelab.services.alpha.rangeEnd" 50200)
        (option "alpha" "homelab.services.alpha.insideRange" 50150)
      ];
      expected = [];
    };

    testNumberJustOutsideARangeFails = {
      expr = summaryOf table [(option "alpha" "homelab.services.alpha.rangeEnd" 50201)];
      expected = [(fault "unheld" "alpha" "homelab.services.alpha.rangeEnd" 50201)];
    };

    # An option the host left undefined has no value to judge, and a value that
    # throws must not stop the check.
    testOptionWithNoValueFails = {
      expr = summaryOf table [
        (actual // {value = null;})
        (option "alpha" "homelab.services.alpha.userId" (throw "boom"))
      ];
      expected = [
        (fault "unset" "alpha" "homelab.services.alpha.listenPort" null)
        (fault "unset" "alpha" "homelab.services.alpha.userId" null)
      ];
    };

    # A value that is not a number cannot be judged against the table, and must not
    # end up printed as one.
    testValueThatIsNotANumberFails = {
      expr = summaryOf table [
        (option "alpha" "homelab.services.alpha.listenPort" "8900")
        (option "alpha" "homelab.services.alpha.userId" [3000])
      ];
      expected = [
        (fault "notNumber" "alpha" "homelab.services.alpha.listenPort" null)
        (fault "notNumber" "alpha" "homelab.services.alpha.userId" null)
      ];
    };

    # Several hosts, several faults, one report.
    testSeveralFailuresAreReportedTogether = {
      expr = summaryOf table [
        actual
        (option "alpha" "homelab.services.alpha.userId" 3001)
        ((option "bravo" "homelab.services.bravo.listenPort" 8900) // {host = "other";})
        (option "gamma" "homelab.services.gamma.port" 1)
      ];
      expected = [
        (fault "unheld" "alpha" "homelab.services.alpha.userId" 3001)
        ((fault "unheld" "bravo" "homelab.services.bravo.listenPort" 8900) // {host = "other";})
        (fault "unknownIdentity" "gamma" "homelab.services.gamma.port" null)
      ];
    };

    # An option whose description is not the helper's is not Registry-backed, so
    # this check says nothing about it.
    testUnrelatedOptionIsLeftAlone = {
      expr = checker.check table [
        {
          host = "box";
          path = "homelab.services.alpha.webDomain";
          description = "Public hostname for Actual Budget.";
          readOnly = false;
          hasDefault = true;
          value = "budget.example";
        }
      ];
      expected = [];
    };

    # Padding the helper's description is not a way out of the check: the opening is
    # enough to be Registry-backed, and a description that stops short of the whole
    # sentence is a failure in its own right.
    testPaddedDescriptionFails = {
      expr = summaryOf table [
        (actual
          // {
            description = (helper.describeIdentity "alpha") + " Set from the module's config.";
          })
      ];
      expected = [
        {
          kind = "notStandard";
          host = "box";
          path = "homelab.services.alpha.listenPort";
          identity = null;
          value = null;
        }
      ];
    };

    # The check recognises an option by the helper's own text, so the two are tied:
    # reword the helper and this fixture fails before the fleet check goes quiet.
    testHelperDescriptionRoundTrips = {
      expr =
        map (name: helper.identityOf (helper.describeIdentity name) == name)
        ["alpha" "questarr" "meshcontrol"];
      expected = [true true true];
    };

    # What the helper makes of the texts an option's description can hold: other text
    # is not Registry-backed, its own names an identity, and its own padded with extra
    # prose is Registry-backed but not the standard sentence, so it names nothing.
    testHelperReadsEveryKindOfDescription = {
      expr =
        map (
          description: let
            read = helper.readDescription description;
            record =
              if read == null
              then {}
              else read;
          in {
            backed = read != null;
            identity = record.identity or null;
            standard = record.standard or false;
          }
        ) [
          ""
          "Some other option."
          (helper.describeIdentity "alpha")
          ((helper.describeIdentity "alpha") + " Extra.")
        ];
      expected = [
        {
          backed = false;
          identity = null;
          standard = false;
        }
        {
          backed = false;
          identity = null;
          standard = false;
        }
        {
          backed = true;
          identity = "alpha";
          standard = true;
        }
        {
          backed = true;
          identity = null;
          standard = false;
        }
      ];
    };

    testFleetReportsEveryOptionAndHost = {
      expr = checker.fleet table [
        actual
        (option "alpha" "homelab.services.alpha.userId" 3001)
        ((option "bravo" "homelab.services.bravo.listenPort" 8222) // {host = "other";})
      ];
      expected = ''
        Registry options: 1 failure(s) over 3 option(s) across 2 host(s)

        fixture.nix: box: homelab.services.alpha.userId (identity alpha), is 3001, which identity alpha does not hold as a user ID; its ID numbers are 3000. Fix: take the number from an entry that holds it, naming that identity in the description.
      '';
    };

    # A clean fleet reports nothing, as coverage's does.
    testFleetPassesWithNothingToReport = {
      expr = checker.fleet table [actual (option "alpha" "homelab.services.alpha.userId" 3000)];
      expected = null;
    };

    # A run that examined no Registry-backed option is a failure, not a pass.
    testFleetFailsWhenNothingIsRegistryBacked = {
      expr = checker.fleet table [
        {
          host = "box";
          path = "networking.hostName";
          description = "The host name.";
          readOnly = false;
          hasDefault = false;
          value = "box";
        }
      ];
      expected = "Registry options: not judged, because none of the 1 option(s) examined carries the helper's description. The helper writes the options the Registry numbers, so this means no numbered option is declared through it, not that the fleet is clean.";
    };

    # A table with a faulty entry is registry-check.nix's to report. Reading one here
    # must still give a failure rather than an evaluation error, which would hide
    # every report: an entry that is not a set holds nothing, and a port whose number
    # is not an integer leaves the identity's other numbers readable.
    testTableEntryThatIsNotASetHoldsNothing = {
      expr = kindsOf (table // {identities = table.identities // {alpha = "not a set";};}) [actual];
      expected = ["unheld"];
    };

    testPortThatIsNotANumberLeavesTheRestReadable = {
      expr = checker.check (
        table
        // {
          identities =
            table.identities
            // {
              alpha =
                table.identities.alpha
                // {
                  ports =
                    table.identities.alpha.ports
                    // {
                      broken = {
                        number = "not a number";
                        protocols = ["tcp"];
                        origin = "upstream";
                      };
                    };
                };
            };
        }
      ) [actual];
      expected = [];
    };

    # The prose a person reads when the check fails.
    testFailureMessage = {
      expr = map (f: f.message) (checker.check table [(option "alpha" "homelab.services.alpha.listenPort" 3000)]);
      expected = [
        "fixture.nix: box: homelab.services.alpha.listenPort (identity alpha), is 3000, which identity alpha holds as a user or group ID, but this option reads a port. Fix: take a number identity alpha holds as a port."
      ];
    };
  }
