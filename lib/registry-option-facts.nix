# The Registry-backed options of one NixOS host, as the option check
# (registry-option-check.nix) reads them: host, option path, description, whether
# it is read-only, whether it declares a default, and its value. The check's
# fixtures build the same shape by hand.
#
# Only Registry-backed options have their values read: the tree holds every option
# nixpkgs declares, many have no default, and forcing an unrelated one stops the
# evaluation before any report exists. The declarations themselves (the description,
# readOnly, whether a default is declared) are data rather than values, so every
# option in the tree is walked for those.
#
# A value stays unevaluated here. An option with no definition and no default throws
# when read, and the check reports that instead of stopping the fleet.
#
# The host is named by the caller rather than read back from `config`, so this reads
# nothing but the options it reports on.
{lib}: hostName: host: let
  helper = import ./registry-option.nix {inherit lib;};

  isOption = node: node._type or null == "option";

  # `_module` holds the module machinery (apply functions, declared paths), never an
  # option, so its subtree is not walked.
  childNames = node: lib.filter (name: name != "_module") (lib.attrNames node);

  walk = prefix: node:
    if isOption node
    then let
      description = node.description or "";
    in
      if helper.readDescription description == null
      then []
      else [
        {
          host = hostName;
          path = lib.concatStringsSep "." prefix;
          inherit description;
          readOnly = node.readOnly or false;
          hasDefault = node ? default;
          inherit (node) value;
        }
      ]
    else if lib.isAttrs node
    then lib.concatMap (name: walk (prefix ++ [name]) node.${name}) (childNames node)
    else [];
in
  walk [] host.options
