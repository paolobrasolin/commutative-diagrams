# commutative-diagrams

[![CTAN release][ctan-shield]][ctan-link]
[![GitHub release][release-shield]][release-link]
[![Project licence][licence-shield]][licence-link]

[ctan-shield]: https://img.shields.io/ctan/v/commutative-diagrams?label=CTAN
[ctan-link]: https://ctan.org/pkg/commutative-diagrams
[release-shield]: https://img.shields.io/github/v/release/paolobrasolin/commutative-diagrams?display_name=release
[release-link]: https://github.com/paolobrasolin/commutative-diagrams/releases/
[licence-shield]: https://img.shields.io/github/license/paolobrasolin/commutative-diagrams
[licence-link]: https://opensource.org/licenses/MIT

A TikZ library that draws commutative diagrams in LaTeX, plain TeX and ConTeXt.

Try it on the [project site](https://paolobrasolin.github.io/commutative-diagrams/): its examples compile in your browser.

> [!NOTE]
> **Were you looking for `CoDi: Commutative Diagrams for TeX`, or `koDi: kommutative Diagramme für TeX`?**
>
> You're in the right place: they're the same library, which now goes only by the name of its package.
> We got your back: the `codi` environment and the `/codi/...` keys still work, and `\usepackage{kodi}` is still supported and will produce warning messages to help you migrate. :heart:

## Installation

You need a TeX distribution with TikZ, from TeX Live 2023 or later.

With TeX Live, run `tlmgr install commutative-diagrams`, or select `commutative-diagrams` in the GUI.

You can also install it by hand: download the package from its [CTAN page](https://ctan.org/pkg/commutative-diagrams), unzip it, and put its `.sty` and `.tex` files next to your document.

The development version is in this repository, and the files to copy are in `src`. With Nix, you can also take it from the flake, where it replaces the copy in TeX Live:

```nix
# inputs.commutative-diagrams.url = "github:paolobrasolin/commutative-diagrams";
pkgs.texliveSmall.withPackages (ps: [
  inputs.commutative-diagrams.packages.${pkgs.stdenv.hostPlatform.system}.default
])
```

## Usage

Read the [manual](http://mirrors.ctan.org/graphics/pgf/contrib/commutative-diagrams/commutative-diagrams-doc.pdf).

## Contributing

Ideas and bug reports are welcome on the [issue tracker](https://github.com/paolobrasolin/commutative-diagrams/issues), and so are [pull requests](https://github.com/paolobrasolin/commutative-diagrams/pulls). The [contributing guide](https://github.com/paolobrasolin/commutative-diagrams/blob/main/CONTRIBUTING.md) explains how to build and test the package.

## License

This project is licensed under the [MIT License](https://opensource.org/licenses/MIT).

## Acknowledgements

As always, [tetrapharmakon](https://github.com/tetrapharmakon).
