{
  description = "Commutative diagrams for TeX";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    systems.url = "github:nix-systems/default";
  };

  outputs = {
    self,
    nixpkgs,
    systems,
  }: let
    inherit (nixpkgs) lib;

    readTLPackagesList = filepath:
      lib.pipe filepath [
        builtins.readFile
        (lib.splitString "\n")
        (lib.remove "")
      ];

    runtimeTLPackages = readTLPackagesList ./dependencies/runtime.texlive-packages.txt;
    buildTLPackages = readTLPackagesList ./dependencies/build.texlive-packages.txt;
    devTLPackages = readTLPackagesList ./dependencies/dev.texlive-packages.txt;

    perSystem = lib.genAttrs (import systems) (
      system: let
        pkgs = nixpkgs.legacyPackages.${system};
      in rec {
        texlive = pkgs.texliveInfraOnly.withPackages (
          ps: map (name: ps.${name}) (runtimeTLPackages ++ buildTLPackages ++ devTLPackages)
        );

        devShell = pkgs.mkShell {
          # NOTE: the manual needs ps2pdf from Ghostscript, and l3build uploads to CTAN with curl.
          packages = [texlive pkgs.ghostscript pkgs.curl];
        };

        formatter = pkgs.alejandra;
      }
    );
  in {
    devShells = lib.mapAttrs (_: s: {default = s.devShell;}) perSystem;
    formatter = lib.mapAttrs (_: s: s.formatter) perSystem;
  };
}
