# n8n-docx-tools — docxtemplater and pizzip for n8n's executeCommand nodes.
#
# A heartbeat workflow renders DOCX templates with `node -` scripts that
# require() both libraries. On the old LXC they came from a global npm
# install; here the n8n unit's NODE_PATH points at this package's
# node_modules instead (modules/services/n8n), whose path carries the same
# nixpkgs `nodejs` this package is built with.
{
  lib,
  buildNpmPackage,
}:
buildNpmPackage {
  pname = "n8n-docx-tools";
  version = "1.0.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./package.json
      ./package-lock.json
    ];
  };

  npmDepsHash = "sha256-WKqWg2Yh8mWalkyQhRYDpwo94GzSioKNQKAjJcOMMcE=";
  dontNpmBuild = true;

  passthru = {
    nodePath = "lib/node_modules/n8n-docx-tools/node_modules";
  };

  meta = {
    description = "docxtemplater and pizzip for n8n executeCommand nodes";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
