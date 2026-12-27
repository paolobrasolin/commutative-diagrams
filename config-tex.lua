-- The regression tests with plain TeX. NOTE: etex makes DVI, and the others make PDF.

checkformat = "tex"
checkengines = { "pdftex", "etex", "xetex", "luatex" }

-- NOTE: these are for LaTeX only.
excludetests = { "kodi", "mandyas-sizes" }
