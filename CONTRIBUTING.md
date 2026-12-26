# Contributing

This guide is for work on the package itself. For ideas and bug reports, use the [issue tracker](https://github.com/paolobrasolin/commutative-diagrams/issues).

## Development environment

The Nix flake supplies all the tools. `nix develop` gives you a TeX Live with l3build and all the dependencies. [direnv](https://direnv.net/) does the same through `.envrc`.

| Command | What it does |
| --- | --- |
| `nix run .#watch` | Build the manual again each time the sources change |
| `l3build doc` | Build the manual, as `build/manual/commutative-diagrams-doc.pdf` |
| `l3build check` | Run the regression tests with every flavour of TeX |
| `l3build check -c config-latex -e pdftex` | Run them with one flavour only |
| `nix run .#coverage` | Run the regression tests with probes, and list the code that no test runs |
| `nix flake check` | Build everything and run all the checks |
| `nix build .#ctan` | Build the zip to upload to CTAN |
| `nix build` | Build the TeX Live package, for use with `texlive.withPackages` |
| `nix fmt` | Format the Nix files |
| `nix run .#serve-site` | Build the project site and serve it at http://127.0.0.1:8000/ |
| `nix run .#check-demo` | Compile the examples of the live demo in a headless browser |
| `nix run .#update-deps` | Write the lists of TeX Live dependencies again |

Run `l3build` commands inside the development shell.

## Sources

`src/` holds the package. Each file starts with the license header.

- `commutative-diagrams.sty`, `commutative-diagrams.tex` and `t-commutative-diagrams.tex` load it in LaTeX, plain TeX and ConTeXt.
- `kodi.sty` loads it under its old name, with warnings.
- `tikzlibrarycommutative-diagrams.code.tex` is the TikZ library. It loads the libraries below, and has a graph of how they depend on each other.

| Library | What it does |
| --- | --- |
| `koinos` | Common macros |
| `bapto` | Names of nodes |
| `katharizo` | Expansion and replacement of characters in names |
| `ektropi` | Search paths for keys |
| `ozos` | Parser of objects |
| `mitra` | Parser of layouts |
| `velos` | Parser of morphisms |
| `ramma` | The `codi` environment, `\obj` and `\mor` |
| `mandyas` | Styles |
| `diorthono` | Fixes for TikZ |

The sources have `<VERSION>`, `<DATE>` and `<YEAR>` where `l3build tag` puts the real values. It changes the files in place, so run it only on a copy. `nix build .#ctan` does that.

## Tests

The regression tests in `testfiles/` record what the package does. `l3build check` runs them, and compares their logs with the `.tlg` files. There is one configuration for each format:

| Configuration | Engines | Flavours of TeX |
| --- | --- | --- |
| `config-tex` | `pdftex`, `etex`, `xetex`, `luatex` | pdftex, etex, xetex, luatex |
| `config-latex` | `pdftex`, `etex`, `xetex`, `luatex` | pdflatex, latex, xelatex, lualatex |
| `config-context` | `luametatex` | context |

To run one test with one flavour, name all three: `l3build check -c config-latex -e pdftex koinos`.

Each test starts from `testfiles/support/cd-test.tex`, which gives one name to what each format writes in its own way. A library has one test, which loads that library alone. A test that makes a TeX error has a file of its own, since ConTeXt stops at the error.

The prefix `TBC:` in the title of a test marks behavior that is not yet confirmed as intended, or a test that may not check what it should. A comment above the test has the open question.

The tests read the package from their own folder. So `nix flake check` also draws a diagram with the package as it is installed, with every flavour of TeX.

When you add a test or change what one logs, read the new log, then save it:

1. Run `l3build save -c config-tex <test>`. This writes the `.tlg` file that all the formats share.
2. Run `l3build check`. The formats must agree, so change the test if TeX and LaTeX log different things.
3. If only ConTeXt differs, run `l3build save -c config-context -e luametatex <test>`. This writes a `.luametatex.tlg` file for ConTeXt alone. Don't leave out `-e`.

`nix flake check` runs the tests on the current TeX Live, and on the final ones of 2023, 2024 and 2025, against the same `.tlg` files.

- Each final TeX Live comes from a nixpkgs input of the flake, pinned by commit.
- ConTeXt doesn't work in the nixpkgs of 2023, so it is not tested there.
- The `nixpkgs` input follows `nixos-unstable`, so it brings each new TeX Live. When a year has its final TeX Live, pin it in the same way.

`nix run .#coverage` shows which code of the package the tests run:

1. It runs `l3build check -c config-coverage`, which runs the tests with LaTeX on LuaTeX, on a copy of the package with probes. `dev/coverage.lua` puts a probe in each macro, in each branch of a conditional, and in each key that has code or a style.
2. It compares the logs with the `.tlg` files. Thus the check also shows that the probes change nothing.
3. It lists the code that no test runs, with its library and its line in `src/`. It also writes the list to `build/test-config-coverage/coverage.txt`.

The report also lists the code that it can't measure: the code for ConTeXt and for other engines, and the code that has no probe.

To measure some tests only, give their names, as in `nix run .#coverage -- bapto`.

When you add code, run `nix run .#coverage`, and add tests for the new code in the list. A test that runs code doesn't always check it: the test checks only what its log records.

`nix flake check` runs the tests on the current TeX Live, and on the final ones of 2023 and 2024, against the same `.tlg` files.

- Each past TeX Live comes from a nixpkgs input of the flake, pinned by commit.
- ConTeXt doesn't work in the nixpkgs of 2023, so it is not tested there.
- The `nixpkgs` input follows `nixos-unstable`, so it brings each new TeX Live. When it does, pin the year that it leaves behind in the same way.

## Documentation

`doc/main.tex` and its chapters hold the manual. `l3build doc` joins them into one file, which is what CTAN gets.

Record each change that users can see in `CHANGELOG.md`, under `[Unreleased]`, in the commit that makes it.

## Dependencies

`dependencies/` lists the TeX Live packages that the project needs, in three lists:

- `runtime` has the packages that the package loads.
- `build` has the packages that its manual loads.
- `dev` has the tools and the flavours of TeX.

The `runtime` and `build` lists are generated. When you change what the package or its manual loads:

1. Add each new package to the correct list by hand. The generation runs in the environment that these lists make, so it needs the new package there first.
2. Run `nix run .#update-deps`.

Keep the `dev` list by hand.

## Site

The project site is https://paolobrasolin.github.io/commutative-diagrams/. Its source is in `site/`:

- `index.html` and `llms.txt` are templates.
- `showcase/` has the examples of the live demo.
- `generate.lua` builds the site from the package as it goes to CTAN.

The page lists the showcase in a comment, with one example on each line: its name, tab label, caption and alt text. `llms.txt` also gets the examples of the manual, in their order.

The page and `llms.txt` are written by hand, apart from the examples. When the package changes what users write or see, update them too. To check the site, serve it with `nix run .#serve-site` and try the live demo.

The live demo compiles in the browser with TikZJax. It can't load files of ours, so `generate.lua` merges the package for LaTeX into one `commutative-diagrams.sty`. The site offers this file as a download too, and sends it to Overleaf.

`nix flake check` builds the site. It fails in three cases:

- A showcase example does not compile.
- The page and `site/showcase` do not list the same examples.
- The package does not merge into one file: it doesn't load one of its libraries, or a library has an `\endinput`.

It doesn't run the live demo. To check that, run `nix run .#check-demo`:

1. It builds the site and opens it in a headless browser: Google Chrome on macOS, Chromium on Linux, or the browser that `$BROWSER` names.
2. It compiles each example of the showcase, and each case of `dev/check-demo.tex`, as edited code.
3. It saves a screenshot of each picture and a report to `check-demo/`, or to the directory that you give it.
4. It fails if a picture doesn't compile, or if a case that expects an error gets none.

It needs network, since TikZJax comes from jsDelivr.

CI deploys the site to GitHub Pages when you push a release tag. To deploy it at another time, run the CI workflow by hand from the Actions tab of the repository: from a tag, it deploys that release again, and from a branch, the development version.

Set up Pages one time, before the first release, in the settings of the repository: make GitHub Actions the source, and let release tags (`v*`) deploy to the `github-pages` environment.

## Continuous integration

CI (`.github/workflows/ci.yml`) runs `nix flake check` for each push. For pull requests and release tags it does so on Linux on Intel, Linux on ARM and macOS, and checks that all three make the same zip.

Builds are reproducible. The version comes from `flake.nix`. The date comes from the last commit, which also sets `SOURCE_DATE_EPOCH`. To check this on your machine, run `nix build .#ctan --rebuild`.

## Releasing

Only a version tag publishes. There are no pre-releases: each run of CI keeps the zip for CTAN as an artifact.

1. Check that the changelog, the manual, `site/llms.txt` and the page of the site all describe the release. Check that `nix flake check` and `nix run .#check-demo` pass.
2. Prepare a release commit:
   - Set `version` in `flake.nix` to the new version, for example `1.2.0`.
   - Move the `[Unreleased]` entries of `CHANGELOG.md` to a section for the new version, and update the links at the bottom.
   - If the release is a major upgrade that CTAN should announce, start that section with a short summary, before its first `###` heading. Without a summary, CTAN announces nothing.
3. Tag the commit with the version and the prefix `v`, for example `v1.2.0`, and push the tag. CI then does these steps in order:
   1. It builds and checks the tag on the three platforms.
   2. It checks that the tag matches `flake.nix`, and that the changelog has notes for it.
   3. It validates the upload with CTAN, and treats warnings as failures.
   4. It publishes a GitHub release with the notes of the changelog.
   5. It uploads the zip to CTAN.
   6. It deploys the site.

   CI does steps 4 to 6 only if steps 1 to 3 pass. If a step fails, fix the cause and run the job again. If the upload to CTAN failed, first look for the confirmation email of CTAN: the upload can be complete in spite of the failure.
4. Set `version` in `flake.nix` to the next minor version with `-dev`, such as `1.3.0-dev`.

To validate an upload with CTAN from your machine:

1. Put the zip in place with `nix build .#ctan && cp result commutative-diagrams-ctan.zip`.
2. Run `l3build upload <version>`.
3. Answer `n` to the question about submitting it.
