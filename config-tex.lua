-- The regression tests with plain TeX. NOTE: etex makes DVI, and the others make PDF.

checkformat = "tex"
checkengines = { "pdftex", "etex", "xetex", "luatex" }

-- NOTE: this is for LaTeX only.
excludetests = { "mandyas-sizes" }
