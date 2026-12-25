{
  description = "pot-action's ci root: the root a GitHub consumer's pot run exports, per commit, with its own kits";

  # the release tarball's pot: a consumer's pot-version must name this one (run.sh refuses another)
  inputs.pot.url = "github:danielnaab/pot/v0.15.1";
  inputs.nixpkgs.follows = "pot/nixpkgs";

  outputs = { self, pot, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      lib = nixpkgs.lib;
      # pot's release, VERSION in core/pot.py (as pot's flake.nix reads it)
      potVersion = builtins.head (builtins.match "VERSION = \"([^\"]+)\"" (lib.findFirst (lib.hasPrefix "VERSION = ")
        (throw "pot: core/pot.py has no VERSION line") (lib.splitString "\n" (builtins.readFile "${pot}/core/pot.py"))));
      root = import ./root.nix { mkRoot = pot.lib.mkRoot; inherit pkgs; };
      # export { tree; kits; }: the root's export (pot's passthru.exportWith) with one repository's kits at one commit.
      #   tree  `git rev-parse HEAD:DIR` of the flake directory the kits were built from
      #   kits  its packages.<system>.pot-kits (a store path or derivation), or null for none
      #   grants  the grants file the export carries (default this root's; export.sh --grants, to try one)
      # Returns { export; image; }: the exported root, a folder with pot-version beside pot's files (run.sh compares
      # it with the tarball's), and its closure image (a program that streams it to stdout).
      export = { tree, kits ? null, grants ? ./grants.json }:
        let
          e = root.passthru.exportWith {
            repoKits = [ { inherit tree kits; } ];
            # every export carries a grants file: grantsFile is ./grants.json inside the export
            inherit grants;
            machine = "ci";
          };
        in {
          export = pkgs.runCommand "pot-export-ci-${potVersion}" { passthru = { inherit (e.passthru) image; }; } ''
            cp -r ${e} $out
            chmod u+w $out
            printf '%s\n' ${lib.escapeShellArg potVersion} > $out/pot-version
          '';
          image = e.passthru.image;
        };
    in
    {
      lib.${system} = { inherit export potVersion; };
      packages.${system} = {
        default = root;
        # an export with no repository kits, for a look at what every export holds
        export-empty = (export { tree = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"; }).export;
      };
      checks.${system}.export-empty = self.packages.${system}.export-empty;
    };
}
