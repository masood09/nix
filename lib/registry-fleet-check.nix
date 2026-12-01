# The registry flake check, run by `just test`: the Registry judged over every
# NixOS host at once, Coverage (registry-coverage.nix) that every number a host
# opens or pins is in the table, and the option check (registry-option-check.nix)
# that every Registry-backed option on a host is written the way the Registry helper
# writes it. Neither builds or deploys anything: both run at eval time.
{
  pkgs,
  table,
  # The `nixosConfigurations` to judge.
  hosts,
}: let
  inherit (pkgs) lib;

  optionChecker = import ./registry-option-check.nix {inherit lib;};
  optionFacts = import ./registry-option-facts.nix {inherit lib;};

  hostList = lib.attrValues hosts;
  coverageFacts = map (host: import ./registry-facts.nix host.config) hostList;

  coverageProblem = (import ./registry-coverage.nix {inherit lib;}).fleet table coverageFacts;

  # A malformed table is reported by coverage, whose own check reads the table's
  # shapes and reports them in place of coverage. The option check is skipped for one
  # because its failures would only restate that fault, and confusingly so: a table
  # read through its own guards reads as an empty one, so every option on every host
  # would come back naming an identity the table does not have. This runs the same
  # table check coverage runs inside its `fleet`, which reports to the reader rather
  # than to a caller, so the judgment is made twice.
  malformed = lib.any (f: f.kind == "malformed") ((import ./registry-check.nix {
      inherit lib;
      # Shapes are judged from the table alone, so any host's `ids` will do.
      inherit (lib.head coverageFacts) ids;
    }).check
    table);

  optionProblem =
    lib.optionals (!malformed)
    (optionChecker.fleet table
      (lib.concatLists (lib.mapAttrsToList (name: host: optionFacts name host) hosts)));

  report = lib.concatStringsSep "\n\n" (lib.filter (p: p != null) [coverageProblem optionProblem]);
in
  if report == ""
  then pkgs.runCommandLocal "registry" {} "touch $out"
  else throw report
