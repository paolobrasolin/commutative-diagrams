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
- Only the release workflow still uses the `Makefile`.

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

CI (`.github/workflows/ci.yml`) runs `nix flake check` for each push.

There are no l3build regression tests yet. The `l3` branch has a sketch of them.
