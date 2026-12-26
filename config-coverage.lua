-- `l3build check -c config-coverage`: run the regression tests on LuaTeX, with a probe in each macro, branch and key of the package, then list the code that no test runs (see dev/coverage.lua).
-- The logs must still match the .tlg files, so the check also shows that the probes change nothing.

local coverage = dofile("dev/coverage.lua")

-- NOTE: the format is LaTeX, since kodi.sty works with no other.
checkformat = "latex"
checkengines = { "luatex" }

-- NOTE: l3build calls this after it copies the package into testdir, which it sets to build/test-config-coverage after this file.
function checkinit_hook()
	return coverage.instrument(sourcefiledir, testdir)
end

-- NOTE: when TeX reports an error in a macro, it quotes the start of the macro, probe included. So let it quote more than usual, to have the probe whole, and take it out of the log. A test whose .tlg has a quote that TeX cut short fails here, so keep the lines that a test quotes short.
errorline = 254
halferrorline = 239
local rewrite = test_types.log.rewrite
test_types.log.rewrite = function(source, result, ...)
	rewrite(source, result, ...)
	coverage.clean(result)
end

local check = target_list.check.func
target_list.check.func = function(names)
	-- NOTE: with --rerun, l3build keeps testdir, so clear the probes that ran before.
	os.remove(testdir .. "/coverage.hits")
	local errorlevel = check(names)
	coverage.report(testdir)
	return errorlevel
end

-- NOTE: the probes need LuaTeX, and the .tlg files come from the package without them.
target_list.save.func = function()
	print("Save the .tlg files with the default configurations: see CONTRIBUTING.md")
	return 1
end
