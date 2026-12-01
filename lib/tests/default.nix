# The registry-table flake check, run by `just preflight`: a derivation that
# evaluates only when the fixture tests pass, the real Registry passes the table
# check and the committed listing matches it. All of it runs at eval time, so
# nothing is built from it.
{
  pkgs,
  # The flake's `lib.registry` and `lib.registryListing`.
  registry,
  listing,
}: let
  inherit (pkgs) lib;

  # Gathered rather than chained with `++`: parenthesised or not, a chain of
  # `import path {inherit lib;}` applications ending a `let` binding does not parse.
  failedTests = builtins.concatLists [
    (import ./registry-check.nix {inherit lib;})
    (import ./registry-coverage.nix {inherit lib;})
    (import ./registry-listing.nix {inherit lib;})
    (import ./registry-option.nix {inherit lib;})
    (import ./registry-option-check.nix {inherit lib;})
  ];

  report = f: "${f.name}\n  expected: ${builtins.toJSON f.expected}\n  got:      ${builtins.toJSON f.result}";

  ids = (import "${pkgs.path}/nixos/modules/misc/ids.nix" {inherit lib;}).config.ids;

  tableFailures = (import ../registry-check.nix {inherit lib ids;}).check registry;

  problem =
    if failedTests != []
    then "Registry: ${toString (lib.length failedTests)} fixture test(s) failed\n\n${lib.concatMapStringsSep "\n\n" report failedTests}"
    else if tableFailures != []
    then "Registry table check: ${toString (lib.length tableFailures)} failure(s)\n\n${lib.concatMapStringsSep "\n" (f: f.message) tableFailures}"
    else if builtins.readFile ../../docs/service-registry.org != listing
    then "docs/service-registry.org: listing is stale: run `just registry`"
    else null;
in
  if problem == null
  then pkgs.runCommandLocal "registry-table" {} "touch $out"
  else throw "${problem}\n"
