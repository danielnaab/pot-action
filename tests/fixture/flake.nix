{
  description = "pot-action's end-to-end fixture: a repository with one repo kit command, greet, that requests nothing";

  # the ci root's pot (root/flake.nix), whose kitsFor builds the bundle
  inputs.pot.url = "github:danielnaab/pot/v0.15.2";
  inputs.nixpkgs.follows = "pot/nixpkgs";

  outputs = { pot, nixpkgs, ... }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      greet = pkgs.writeShellApplication {
        name = "greet";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''echo "greet: $(wc -l < README.md) line(s) in README.md, run as $(id -u)"'';
        meta.description = "Count README.md's lines (pot-action's fixture command)";
      };
    in
    {
      packages.x86_64-linux.pot-kits = pot.lib.pot.kitsFor {
        inherit pkgs;
        self = {
          file = "flake.nix";
          kit = {
            version = "1.2";
            commands.greet = { program = pkgs.lib.getExe greet; access = "read"; description = greet.meta.description; };
          };
        };
      };
    };
}
