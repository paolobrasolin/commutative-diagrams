-- The regression tests with ConTeXt. NOTE: no other format has this engine, so the .luametatex.tlg files are the logs of ConTeXt.

checkformat = "context"
checkengines = { "luametatex" }

-- NOTE: ConTeXt keeps its format and its file database in a tree inside the build directory, so the tests never use or change the tree of the user. They depend on the version of ConTeXt, so make them each time.
function checkinit_hook()
	os.setenv("TEXMFVAR", abspath(builddir) .. "/texmf-var")
	local errorlevel = run(currentdir, "mtxrun --generate > " .. os_null) + run(currentdir, "context --make > " .. os_null)
	if errorlevel ~= 0 then
		print("ConTeXt could not make its format: run `context --make` to see why")
	end
	return errorlevel
end

-- NOTE: these are for LaTeX only.
excludetests = { "kodi", "mandyas-sizes" }
