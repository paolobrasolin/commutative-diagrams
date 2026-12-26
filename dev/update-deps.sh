#!/usr/bin/env bash
# Writes the lists of TeX Live packages that the package and its manual need, in dependencies/.
# TeX records each file that it reads, and in Nix the real path of a file has the name of its TeX Live package.
# Run it with `nix run .#update-deps`, which sets TEXLIVE_NAMES to a file with the names of all the packages.
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Reads .fls files, and prints the names of the packages that have the files in them.
packages_of() {
	# NOTE: each run also reads its format, which is not a dependency of ours.
	sed -n 's/^INPUT \(\/.*\)/\1/p' "$@" | grep -v '\.fmt$' | sort -u | xargs realpath |
		sed -n 's|^/nix/store/[a-z0-9]*-\([^/]*\)-tex/.*|\1|p' | sort -u |
		# NOTE: what follows the name is a version, which starts with a digit, but so can a part of the name, as in pst-3dplot: the longest known name wins.
		awk 'NR == FNR { known[$0]; next } { name = $0; while (!(name in known) && sub(/-[^-]*$/, "", name)); if (name in known) print name; else { print "unknown package: " $0 > "/dev/stderr"; exit 1 } }' "$TEXLIVE_NAMES" - | sort -u
}

# Prints the lines of the standard input that are in none of the given files.
except() { grep -vxF -f <(cat "$@") || true; }

# The package, with each engine, in LaTeX and in plain TeX. NOTE: ConTeXt doesn't record its files, and has what it needs in itself and in pgf.
# The same documents without the package tell what any document needs, which is not a dependency of ours.
l3build install --texmfhome "$work/texmf" >/dev/null
export TEXMFHOME="$work/texmf"
mkdir "$work/with" "$work/without"
diagram='\obj{ A & B \\ }; \mor A f:-> B;'
printf '%s\n' '\documentclass{minimal}' '\usepackage{commutative-diagrams}' '\begin{document}' '\begin{codi}' "$diagram" '\end{codi}' '\end{document}' >"$work/with/latex.tex"
printf '%s\n' '\documentclass{minimal}' '\begin{document}' '$A \to B$' '\end{document}' >"$work/without/latex.tex"
printf '%s\n' '\input{commutative-diagrams}' '\codi' "$diagram" '\endcodi' '\bye' >"$work/with/plain.tex"
printf '%s\n' '$A \to B$' '\bye' >"$work/without/plain.tex"
for directory in with without; do
	cd "$work/$directory"
	for engine in pdflatex xelatex lualatex; do $engine -recorder -interaction=batchmode -jobname=$engine latex.tex >/dev/null; done
	for engine in pdftex xetex luatex; do $engine -recorder -interaction=batchmode -jobname=$engine plain.tex >/dev/null; done
	cd "$OLDPWD"
	packages_of "$work/$directory"/*.fls >"$work/$directory/packages"
done
except "$work/without/packages" dependencies/dev.texlive-packages.txt <"$work/with/packages" >"$work/runtime"

# The manual, and the documents that it makes for the examples of other packages.
l3build doc >/dev/null
cp -r build/doc "$work/doc"
(
	cd "$work/doc"
	pdflatex -recorder -interaction=batchmode commutative-diagrams-doc.tex >/dev/null
	for picture in alternatives-*-pic.tex; do latex -recorder -interaction=batchmode "$picture" >/dev/null; done
	# NOTE: the example of pst-node goes through dvips, which loads PostScript files that TeX doesn't see. It has no recorder, but prints the files that it opens.
	KPATHSEA_DEBUG=4 dvips -q alternatives-pstnode-pic.dvi 2>&1 | sed -n 's/.*kdebug:fopen(\(\/[^,]*\), *r.*/INPUT \1/p' >dvips.fls
)
{ packages_of "$work"/doc/*.fls && printf '%s\n' dvips; } | sort -u |
	except "$work/runtime" dependencies/dev.texlive-packages.txt >"$work/build"

cp "$work/runtime" dependencies/runtime.texlive-packages.txt
cp "$work/build" dependencies/build.texlive-packages.txt
