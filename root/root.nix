# pot-action's ci root: the root every GitHub consumer's pot run shares (machine "ci"). It is the side that grants,
# so it lives here, which only Daniel merges, never in the repository it grants to.
#   mkRoot  pot.lib.mkRoot (inputs.pot)
#   pkgs    pot's nixpkgs
# No bindings (no credential, no mcp, no nix), no root kits, no tools beyond pot's standard set, no host paths. The
# docker program only satisfies mkRoot: an exported run takes the engine from POT_ENGINE_PROGRAM (pot-action's run.sh).
{ mkRoot, pkgs }:

mkRoot {
  inherit pkgs;
  name = "ci";
  container = { engine = "docker"; program = pkgs.docker-client; };
  defaultBackend = "container";
}
