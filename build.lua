module = "commutative-diagrams"

-- NOTE: the package is for every TeX format, so it lives in tex/generic and doc/generic, not in the latex trees of l3build's default.
tdsroot = "generic"

-- NOTE: listed by name, since l3build leaves out of the documentation any file that matches sourcefiles: "*.tex" would leave out the source of the manual.
sourcefiledir = "src"
sourcefiles = {
	"commutative-diagrams.sty",
	"commutative-diagrams.tex",
	"kodi.sty",
	"t-commutative-diagrams.tex",
	"tikzlibrarycommutative-diagrams*.code.tex",
}
installfiles = sourcefiles
unpackfiles = {}

tdslocations = {
	"tex/context/third/commutative-diagrams/t-commutative-diagrams.tex",
	"tex/latex/commutative-diagrams/*.sty",
	"tex/plain/commutative-diagrams/commutative-diagrams.tex",
}

-- NOTE: the files go to four places of the TeX tree, so CTAN gets a TDS zip along with the flat upload.
packtdszip = true

-- NOTE: CTAN gets doc/README. The README.md of the repository is for GitHub.
textfiledir = "doc"
textfiles = { "README" }

-- The manual: doc/main.tex and its chapters, joined into one file, which is what CTAN gets.

docfiledir = "build/manual"
typesetfiles = { "commutative-diagrams-doc.tex" }

-- NOTE: the manual draws the examples of xypic and pst-node in documents of their own, so it needs the shell, and ps2pdf from Ghostscript.
typesetopts = "-interaction=nonstopmode -shell-escape"

local function join(name)
	local lines = {}
	for line in io.lines("doc/" .. name .. ".tex") do
		local chapter = line:match("^\\input{(.*)}$")
		lines[#lines + 1] = chapter and join(chapter) or line .. "\n"
	end
	return table.concat(lines)
end

local typeset_docs = doc
function doc(names)
	mkdir(docfiledir)
	local file = assert(io.open(docfiledir .. "/" .. typesetfiles[1], "w"))
	file:write(join("main"))
	file:close()
	return typeset_docs(names)
end
target_list.doc.func = doc

-- The regression tests: `l3build check` runs them with each format of TeX, and with all the engines of each format.

checkconfigs = { "config-tex", "config-latex", "config-context" }

-- NOTE: this ends the log of each test with the exit status of TeX. So errors count even before the test starts, as when the package does not load.
recordstatus = true

-- NOTE: the l3build of TeX Live 2023 and 2024 records a failure as 256, and later ones as 1, so record 1 with all of them.
local rewrite_log_with_status = rewrite_log
function rewrite_log(source, result, engine, errorlevels)
	for run, errorlevel in pairs(errorlevels) do
		errorlevels[run] = errorlevel == 0 and 0 or 1
	end
	return rewrite_log_with_status(source, result, engine, errorlevels)
end

-- Version and date

tagfiles = { "src/*.sty", "src/*.tex", "doc/main.tex" }

function update_tag(filename, content, tagname, tagdate)
	content = string.gsub(content, "<VERSION>", tagname)
	content = string.gsub(content, "<DATE>", (string.gsub(tagdate, "-", "/")))
	content = string.gsub(content, "<YEAR>", (string.sub(tagdate, 1, 4)))
	return content
end

-- NOTE: `l3build upload <version>` validates the upload with CTAN, then asks before submitting it.
uploadconfig = {
	author = "Paolo Brasolin",
	uploader = "Paolo Brasolin",
	email = "paolo.brasolin@gmail.com",
	license = "mit",
	summary = "CoDi: Commutative Diagrams for TeX",
	ctanPath = "/graphics/pgf/contrib/commutative-diagrams",
	home = "https://paolobrasolin.github.io/commutative-diagrams/",
	repository = "https://github.com/paolobrasolin/commutative-diagrams",
	bugtracker = "https://github.com/paolobrasolin/commutative-diagrams/issues",
}
