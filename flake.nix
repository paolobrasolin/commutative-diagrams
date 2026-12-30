{
  description = "Commutative diagrams for TeX";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # NOTE: the final release of each TeX Live we support, at the same commits as in string-diagrams; pinned by commit, so that they never move.
    nixpkgs-texlive-2023.url = "github:NixOS/nixpkgs/e52b38ae97ac6683b81bed7fc07f5d896186e4b3";
    nixpkgs-texlive-2024.url = "github:NixOS/nixpkgs/43d524e00e8299f0d0003cf956151bfc5b66b9ee";
    nixpkgs-texlive-2025.url = "github:NixOS/nixpkgs/9114a731a9c6b2b3bdf6865b7f6134bccc58afaf";
    systems.url = "github:nix-systems/default";
  };

  outputs = {
    self,
    nixpkgs,
    nixpkgs-texlive-2023,
    nixpkgs-texlive-2024,
    nixpkgs-texlive-2025,
    systems,
  }: let
    inherit (nixpkgs) lib;

    # NOTE: bump this in the release commit, along with the changelog.
    version = "1.2.0-dev";

    # NOTE: the commit date stamps the package and seeds SOURCE_DATE_EPOCH, so each commit always yields the same artifacts.
    date = lib.concatStringsSep "-" [
      (builtins.substring 0 4 self.lastModifiedDate)
      (builtins.substring 4 2 self.lastModifiedDate)
      (builtins.substring 6 2 self.lastModifiedDate)
    ];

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

        # The CTAN upload (out) and the TDS tree (tds), from a single l3build run.
        ctan = pkgs.stdenvNoCC.mkDerivation {
          pname = "commutative-diagrams-ctan";
          inherit version;

          outputs = ["out" "tds"];

          src = lib.fileset.toSource {
            root = ./.;
            # NOTE: `l3build ctan` starts the tests, so it needs their configurations. It gets no tests here, so it runs none.
            fileset = lib.fileset.unions [
              ./build.lua
              ./config-context.lua
              ./config-latex.lua
              ./config-tex.lua
              ./doc
              ./src
            ];
          };

          nativeBuildInputs = [
            texlive
            pkgs.ghostscript
            pkgs.zip
            pkgs.writableTmpDirAsHomeHook
          ];

          env = {
            SOURCE_DATE_EPOCH = toString self.lastModified;
            FORCE_SOURCE_DATE = "1";
          };

          dontConfigure = true;
          dontFixup = true;

          buildPhase = ''
            runHook preBuild
            l3build tag --date ${date} ${version}
            l3build ctan
            runHook postBuild
          '';

          # NOTE: l3build stamps zip entries with the current time, so we zip both trees again deterministically.
          installPhase = ''
            runHook preInstall

            zipTree() {
              find . -exec touch --no-dereference --date=@$SOURCE_DATE_EPOCH {} +
              find . -type f | sed 's|^\./||' | LC_ALL=C sort | TZ=UTC zip -X -D -@ "$1"
            }

            cd build/distrib
            rm tds/*.zip ctan/*.zip
            chmod -R u=rwX,go=rX tds ctan
            cp -r tds $tds
            (cd tds && zipTree ../ctan/commutative-diagrams.tds.zip)
            (cd ctan && zipTree ../ctan.zip)
            mv ctan.zip $out

            runHook postInstall
          '';
        };

        # The package in the shape expected by texlive.withPackages.
        commutative-diagrams = pkgs.stdenvNoCC.mkDerivation {
          pname = "commutative-diagrams";
          inherit version;

          outputs = ["tex" "texdoc"];

          # NOTE: multiple-outputs.sh fails if $out is not defined
          preHook = ''
            out="''${tex-}"
          '';

          dontUnpack = true;
          dontBuild = true;

          installPhase = ''
            runHook preInstall
            mkdir -p $tex $texdoc
            cp -r --no-preserve=mode ${ctan.tds}/tex $tex/
            cp -r --no-preserve=mode ${ctan.tds}/doc $texdoc/
            runHook postInstall
          '';

          passthru.tlDeps = ps: map (name: ps.${name}) runtimeTLPackages;

          meta = {
            description = "Commutative diagrams for TeX";
            homepage = "https://github.com/paolobrasolin/commutative-diagrams";
            license = lib.licenses.mit;
            platforms = lib.platforms.all;
          };
        };

        # The project site: a few examples, rendered and editable, with the manual itself.
        site = pkgs.stdenvNoCC.mkDerivation {
          pname = "commutative-diagrams-site";
          inherit version;

          src = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./doc
              ./site
            ];
          };

          nativeBuildInputs = [
            texlive
            pkgs.poppler-utils
            pkgs.writableTmpDirAsHomeHook
          ];

          env = {
            SOURCE_DATE_EPOCH = toString self.lastModified;
            FORCE_SOURCE_DATE = "1";
          };

          dontConfigure = true;
          dontFixup = true;

          # NOTE: from the TDS tree of the CTAN upload, so the site has the same package and manual as the release.
          buildPhase = ''
            runHook preBuild
            texlua site/generate.lua ${ctan.tds} build $out ${version}
            runHook postBuild
          '';

          dontInstall = true;
        };

        serve-site = pkgs.writeShellApplication {
          name = "commutative-diagrams-serve-site";
          runtimeInputs = [pkgs.python3];
          text = ''
            echo "Serving the site at http://127.0.0.1:8000/"
            python3 -m http.server --bind 127.0.0.1 --directory ${site} 8000
          '';
        };

        # NOTE: TikZJax comes from jsDelivr, so this needs network and can't be a check of the flake. nixpkgs has no Chromium for macOS, so there it uses Google Chrome, or the browser that $BROWSER names.
        check-demo = pkgs.writeShellApplication {
          name = "commutative-diagrams-check-demo";
          runtimeInputs = [pkgs.nodejs];
          text = ''
            export SITE=${site}
            export CASES=${./dev/check-demo.tex}
            export PLAYWRIGHT_CORE=${pkgs.playwright-driver}
            export BROWSER="''${BROWSER:-${
              if pkgs.stdenv.hostPlatform.isDarwin
              then "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
              else "${pkgs.chromium}/bin/chromium"
            }}"
            node ${./dev/check-demo.mjs} "$@"
          '';
        };

        # The checks that run the regression tests on the TeX Live of a nixpkgs, one for each flavour of TeX.
        testsChecks = name: nixpkgsOfTeXLive: flavours: let
          # NOTE: this leaves out the packages of the manual, so the tests also check that the runtime list is complete.
          texliveOfTests = nixpkgsOfTeXLive.legacyPackages.${system}.texliveInfraOnly.withPackages (
            ps: map (name: ps.${name}) (runtimeTLPackages ++ devTLPackages)
          );
        in
          lib.mapAttrs' (flavour: options:
            lib.nameValuePair "${name}-${flavour}" (
              pkgs.runCommand "commutative-diagrams-${name}-${flavour}" ({
                  src = lib.fileset.toSource {
                    root = ./.;
                    fileset = lib.fileset.unions [
                      ./build.lua
                      ./config-context.lua
                      ./config-latex.lua
                      ./config-tex.lua
                      ./src
                      ./testfiles
                    ];
                  };
                  nativeBuildInputs = [texliveOfTests pkgs.writableTmpDirAsHomeHook];
                }
                # NOTE: l3build resets TEXMFCNF, which breaks the formats of TeX and LaTeX in the pinned nixpkgs (nixpkgs#352194). ConTeXt doesn't need this, since it finds its files in its own way.
                // lib.optionalAttrs (nixpkgsOfTeXLive.outPath != nixpkgs.outPath && flavour != "context") {
                  TEXMF = "${texliveOfTests}/";
                }) ''
                cp -r $src/. .
                chmod -R u+w .
                l3build check --halt-on-error ${options}
                mkdir $out
              ''
            ))
          flavours;

        flavours = {
          pdftex = "-c config-tex -e pdftex";
          etex = "-c config-tex -e etex";
          xetex = "-c config-tex -e xetex";
          luatex = "-c config-tex -e luatex";
          pdflatex = "-c config-latex -e pdftex";
          latex = "-c config-latex -e etex";
          xelatex = "-c config-latex -e xetex";
          lualatex = "-c config-latex -e luatex";
          context = "-c config-context";
        };

        checks =
          testsChecks "tests" nixpkgs flavours
          # NOTE: the ConTeXt of 2023 doesn't work in this nixpkgs: it stops with an error in its own scripts, even on an empty document.
          // testsChecks "tests-2023" nixpkgs-texlive-2023 (removeAttrs flavours ["context"])
          // testsChecks "tests-2024" nixpkgs-texlive-2024 flavours
          // testsChecks "tests-2025" nixpkgs-texlive-2025 flavours
          // {
            # NOTE: building the site checks it too: the showcase compiles, the page lists exactly the examples of site/showcase, and the whole package merges into one file.
            inherit site;

            # NOTE: TeX Live already ships commutative-diagrams, so this checks our build replaces it; texliveBasic lacks pgf, so this also checks tlDeps.
            # NOTE: the regression tests read the package from their own folder, so only this check sees that every flavour of TeX finds it where it is installed.
            with-packages =
              pkgs.runCommand "commutative-diagrams-with-packages" {
                nativeBuildInputs = [
                  ((pkgs.texliveBasic.withPackages (ps: [ps.commutative-diagrams ps.babel-french] ++ map (name: ps.${name}) devTLPackages)).withPackages (_: [commutative-diagrams]))
                  pkgs.writableTmpDirAsHomeHook
                ];
              } ''
                cat > plain.tex <<'EOF'
                \input commutative-diagrams
                \codi
                  \obj{ A & B \\ };
                  \mor A f:-> B;
                \endcodi
                \bye
                EOF
                for tex in etex pdftex xetex luatex; do
                  $tex -interaction=nonstopmode -halt-on-error plain.tex
                done

                cat > latex.tex <<'EOF'
                \documentclass{article}
                \usepackage{commutative-diagrams}
                \begin{document}
                \begin{codi}
                  \obj{ A & B \\ };
                  \mor A f:-> B;
                \end{codi}
                \end{document}
                EOF
                for tex in latex pdflatex xelatex lualatex; do
                  $tex -interaction=nonstopmode -halt-on-error latex.tex
                  grep -F "Package: commutative-diagrams ${lib.replaceStrings ["-"] ["/"] date} ${version}" latex.log
                done

                # NOTE: with pdfLaTeX, babel makes ; and : active in French. No regression test loads babel.
                sed 's/{article}/[french]&\\usepackage{babel}/' latex.tex > babel.tex
                pdflatex -interaction=nonstopmode -halt-on-error babel.tex

                cat > context.tex <<'EOF'
                \usemodule[commutative-diagrams]
                \starttext
                \startcodi
                  \obj{ A & B \\ };
                  \mor A f:-> B;
                \stopcodi
                \stoptext
                EOF
                mtxrun --generate > /dev/null
                context --make > /dev/null
                context --nonstopmode context.tex

                mkdir $out
              '';

            # NOTE: with tagging on, LaTeX collects each formula whole, but an object or a label opens its formula in one place and closes it in another.
            tagging =
              pkgs.runCommand "commutative-diagrams-tagging" {
                nativeBuildInputs = [
                  (pkgs.texliveBasic.withPackages (ps: [commutative-diagrams ps.latex-lab ps.tagpdf ps.pdfmanagement-testphase ps.lm]))
                  pkgs.writableTmpDirAsHomeHook
                ];
              } ''
                cat > tagged.tex <<'EOF'
                \DocumentMetadata{tagging=on, lang=en}
                \documentclass{article}
                \usepackage{lmodern}
                \usepackage{commutative-diagrams}
                \begin{document}
                \begin{codi}
                  \obj (A) at (0,0) {A};
                  \obj (B) at (3,0) {B};
                  \mor A f:-> B;
                \end{codi}

                \begin{codi}[alt={a square with the arrows f, g and h}]
                  \obj{ A & |[draw] (X)| B \\ C & D \\ };
                  \mor A f:-> X g:-> D;
                  \mor[swap] A -> C h:-> D;
                \end{codi}
                \end{document}
                EOF
                for tex in pdflatex lualatex; do
                  $tex -interaction=nonstopmode -halt-on-error tagged.tex
                done
                mkdir $out
              '';

            # NOTE: the flat upload and the TDS zip must hold the same files, with the version and the date filled in.
            ctan-files = pkgs.runCommand "commutative-diagrams-ctan-files" {nativeBuildInputs = [pkgs.unzip];} ''
              mkdir ctan tds
              unzip -q ${ctan} -d ctan
              unzip -q ctan/commutative-diagrams.tds.zip -d tds
              (cd ctan/commutative-diagrams && find . -type f -printf '%f\n') | sort > flat
              find tds -type f -printf '%f\n' | sort > nested
              diff flat nested
              if grep -rE '<(VERSION|DATE|YEAR)>' ctan tds; then exit 1; fi
              mkdir $out
            '';
          };

        watch = pkgs.writeShellApplication {
          name = "commutative-diagrams-watch";
          runtimeInputs = [texlive pkgs.entr pkgs.ghostscript];
          text = ''
            printf '%s\n' build.lua doc/*.tex src/* | entr -c l3build doc
          '';
        };

        coverage = pkgs.writeShellApplication {
          name = "commutative-diagrams-coverage";
          runtimeInputs = [texlive];
          text = ''
            l3build check -c config-coverage "$@"
          '';
        };

        mutation = pkgs.writeShellApplication {
          name = "commutative-diagrams-mutation";
          runtimeInputs = [texlive];
          text = ''
            l3build check -c config-mutation "$@"
          '';
        };

        update-deps = pkgs.writeShellApplication {
          name = "commutative-diagrams-update-deps";
          runtimeInputs = [texlive pkgs.coreutils pkgs.gawk pkgs.ghostscript pkgs.gnugrep pkgs.gnused];
          text = ''
            TEXLIVE_NAMES=${pkgs.writeText "texlive-names" (lib.concatLines (lib.attrNames pkgs.texlivePackages))} bash ${./dev/update-deps.sh}
          '';
        };
      }
    );
  in {
    packages =
      lib.mapAttrs (_: s: {
        inherit (s) ctan commutative-diagrams site;
        default = s.commutative-diagrams;
      })
      perSystem;

    checks = lib.mapAttrs (_: s: s.checks) perSystem;

    apps =
      lib.mapAttrs (_: s: {
        watch = {
          type = "app";
          program = lib.getExe s.watch;
          meta.description = "Rebuild the manual whenever the sources change";
        };
        coverage = {
          type = "app";
          program = lib.getExe s.coverage;
          meta.description = "Run the regression tests with probes, and list the code of the package that no test runs";
        };
        mutation = {
          type = "app";
          program = lib.getExe s.mutation;
          meta.description = "Break the package in one place at a time, and list what no regression test notices";
        };
        update-deps = {
          type = "app";
          program = lib.getExe s.update-deps;
          meta.description = "Regenerate the lists of TeX Live dependencies";
        };
        serve-site = {
          type = "app";
          program = lib.getExe s.serve-site;
          meta.description = "Build the site and serve it locally";
        };
        check-demo = {
          type = "app";
          program = lib.getExe s.check-demo;
          meta.description = "Compile the examples of the live demo in a headless browser, with TikZJax";
        };
      })
      perSystem;

    devShells = lib.mapAttrs (_: s: {default = s.devShell;}) perSystem;
    formatter = lib.mapAttrs (_: s: s.formatter) perSystem;
  };
}
