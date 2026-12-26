# AGENTS.md

This file provides guidance to coding agents when working with code in this repository.

## Project Overview

CoDi (Commutative Diagrams for TeX) is a TikZ library for creating commutative diagrams in TeX documents. Previously known as koDi, it was renamed due to CTAN naming restrictions, but backward compatibility is maintained.

## Repository Structure

- `src/`: Source code files. Each one starts with the license header.
  - `tikzlibrarycommutative-diagrams.*.code.tex`: Core TikZ library components
  - `commutative-diagrams.sty`: LaTeX package
  - `commutative-diagrams.tex`: Plain TeX implementation
  - `t-commutative-diagrams.tex`: ConTeXt implementation
  - `kodi.sty`: Backward compatibility with the former name
- `doc/`: Source of the manual (`main.tex` and its chapters) and the README for CTAN
- `features/`: Cucumber features, with their test harness
- `build.lua`: l3build configuration
- `flake.nix`: Development shell, package, CTAN zip and checks
- `dependencies/`: TeX Live packages that the package (`runtime`), its manual (`build`) and the tools (`dev`) need
- `build/`: Everything that l3build generates

## Development Commands

Run `l3build` inside the development shell (`nix develop`, or direnv).

| Command | What it does |
| --- | --- |
| `l3build doc` | Build the manual, as `build/manual/commutative-diagrams-doc.pdf` |
| `l3build features` | Run the Cucumber features with every flavour of TeX |
| `l3build features pdflatex context` | Run them with some flavours only |
| `l3build install` | Install the package in the TeX tree of the user |
| `nix build .#ctan` | Build the zip to upload to CTAN |
| `nix flake check` | Build everything and run all the checks, with the features |
| `nix build .#checks.<system>.features-context` | Run the check of one flavour, on a system such as `x86_64-linux` |
| `nix run .#update-gems` | Update `Gemfile.lock` and `gemset.nix` |
| `nix fmt` | Format the Nix files |

- `l3build features` installs the package in `build/texmf` and points `TEXMFHOME` there, so it never uses the TeX tree of the user.
- To run one feature, run `l3build features` first, then `TEXMFHOME=$PWD/build/texmf TEXMFVAR=$PWD/build/texmf-var FLAVOUR=pdflatex cucumber features/generic/velos/velos.feature`. After a change to `src/`, `l3build install --texmfhome $PWD/build/texmf` updates the package there.
- The sources have `<VERSION>`, `<DATE>` and `<YEAR>` where `l3build tag` puts the real values. It edits the files in place, so run it only on a copy: `nix build .#ctan` does that.
- Nothing uses the `Makefile` any more.

## Code Structure

CoDi is divided into several components (TikZ libraries):

- `bapto`: Symbol naming utilities
- `diorthono`: Diagram correction utilities
- `ektropi`: Key management utilities
- `katharizo`: String sanitization utilities
- `koinos`: Common macros
- `mandyas`: Style layer
- `mitra`: Morphism styling utilities
- `ozos`: Object styling utilities
- `ramma`: Arrow styling utilities
- `velos`: Path utilities

The library dependency structure is dynamic, with each component potentially depending on others. The Guardfile contains code to detect and rebuild dependent components when changes are made.

## Testing Architecture

The Cucumber features test each component, with nine flavours of TeX: etex, pdftex, xetex, luatex, latex, pdflatex, xelatex, lualatex and context. The Ruby code in `features/support/` writes a document for each scenario, compiles it, and compares its log with what the scenario expects.

`nix flake check` runs the features on the current TeX Live, and on the final ones of 2023 and 2024. The `nixpkgs-texlive-*` inputs of the flake pin those. ConTeXt doesn't work in the one of 2023, so it isn't tested there.

CI (`.github/workflows/ci.yml`) runs `nix flake check` for each push. For pull requests and release tags it does so on Linux on Intel, Linux on ARM and macOS, and checks that all three make the same zip.

There are no l3build regression tests yet. The `l3` branch has a sketch of them.

## Releasing

Only a version tag publishes. There are no pre-releases: each run of CI keeps the zip for CTAN as an artifact.

1. Prepare a release commit:
   - Set `version` in `flake.nix` to the new version, for example `1.2.0`.
   - Move the `[Unreleased]` entries of `CHANGELOG.md` to a section for the new version, and update the links at the bottom.
   - If CTAN should announce the release, start that section with a short summary, before its first `###` heading. CTAN only announces major upgrades. Without a summary, it announces nothing.
2. Tag the commit with the version and the prefix `v`, for example `v1.2.0`, and push the tag. CI then does these steps in order:
   1. It builds and checks the tag on the three platforms.
   2. It checks that the tag matches `flake.nix`, and that the changelog has notes for it.
   3. It validates the upload with CTAN, and treats warnings as failures.
   4. It publishes a GitHub release with the notes of the changelog.
   5. It uploads the zip to CTAN.

   CI does steps 4 and 5 only if steps 1 to 3 pass. If a step fails, fix the cause and run the job again. If the upload to CTAN failed, first look for the confirmation email of CTAN: the upload can be complete in spite of the failure.
3. Set `version` in `flake.nix` to the next minor version with `-dev`, such as `1.3.0-dev`.
