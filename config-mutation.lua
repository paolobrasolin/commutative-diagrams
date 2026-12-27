-- `l3build check -c config-mutation`: break the package in one place at a time, run the regression tests that reach this place, and list what no test notices (see dev/mutation.lua).
-- To break some libraries only, give their names: `l3build check -c config-mutation velos`.

local mutation = dofile("dev/mutation.lua")

checkformat = "latex"
checkengines = { "pdftex" }

target_list.check.func = function(names)
	-- NOTE: the main process starts this configuration again for each process that runs the mutants.
	local worker = os.getenv("MUTATION_WORKER")
	if worker then return mutation.worker(tonumber(worker)) end
	return mutation.main(names)
end

target_list.save.func = function()
	print("Save the .tlg files with the default configurations: see CONTRIBUTING.md")
	return 1
end
