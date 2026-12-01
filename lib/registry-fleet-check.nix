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

  # A malformed table is reported by coverage, which is the only one of the two
  # that can read one. The option check reads the table's entries, so it stays out
  # of the way rather than failing on a table its own check has already described.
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
