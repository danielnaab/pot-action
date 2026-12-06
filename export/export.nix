# export.sh's expression: the ci root's export (root/flake.nix lib.x86_64-linux.export) for one repository's kits at
# one commit. export.sh passes each argument with --argstr ("" for none) and builds `export` or `image`.
#   rootFlake  the root's flake reference (path:…/root)
#   tree       `git rev-parse HEAD:DIR` of the flake directory the kits were built from
#   kits       that directory's packages.x86_64-linux.pot-kits, a store path, or "" for none
#   grants     a grants file to carry instead of the root's grants.json (local mode, to try one), or ""
{ rootFlake, tree, kits ? "", grants ? "" }:

let
  root = builtins.getFlake rootFlake;
in
root.lib.x86_64-linux.export ({
  inherit tree;
  kits = if kits == "" then null else builtins.storePath kits;
} // (if grants == "" then { } else { grants = builtins.path { path = /. + grants; name = "grants.json"; }; }))
