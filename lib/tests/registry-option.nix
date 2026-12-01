# Fixture tests for lib/registry-option.nix.
{lib}: let
  id = number: origin: {inherit number origin;};

  helper = import ../registry-option.nix {
    inherit lib;
    table = {
      identities = {
        own = {uid = id 3000 "assigned";};
        split = {
          uid = id 293 "upstream";
          gid = id 287 "upstream";
        };
        shared = {gid = id 169 "upstream";};
        # Like an arr service: its primary group is another identity's.
        member = {uid = id 306 "upstream";};
      };
    };
  };

  gidOf = name: (helper.forIdentity name).gid;
in
  lib.runTests {
    # An `assigned` uid's gid is the same number, by the Registry's rule.
    testGidOfAnAssignedIdentity = {
      expr = gidOf "own";
      expected = 3000;
    };

    testGidListedForASplitOrAGroup = {
      expr = [(gidOf "split") (gidOf "shared")];
      expected = [287 169];
    };

    # Nothing in the table says what this account's group is.
    testNoGidIsGuessedForAnUpstreamUid = {
      expr = (builtins.tryEval (gidOf "member")).success;
      expected = false;
    };

    # A module that takes only the uid must not be stopped by that.
    testTheRestOfSuchAnIdentityStillReads = {
      expr = (helper.forIdentity "member").entry.uid.number;
      expected = 306;
    };

    testOptionIsReadOnlyWithNoDefault = {
      expr = let
        option = (helper.forIdentity "own").option lib.types.port;
      in {
        inherit (option) readOnly description;
        hasDefault = option ? default;
      };
      expected = {
        readOnly = true;
        hasDefault = false;
        description = "Taken from the Registry (lib/registry.nix, identity own). Change the number there; a host needing a different number is a new identity.";
      };
    };
  }
