-- Measures which code of the package the regression tests check: `l3build check -c config-mutation` loads it (see config-mutation.lua).
--
-- dev/coverage.lua shows the code that the tests run. This goes further: it breaks the package in one place at a time, and runs the tests that reach this place. If all of them still pass, no test checks what this place does. In the usual terms, each broken copy is a mutant, and one that passes the tests survives.
--
-- `mutants_of` makes these mutants, where they have a meaning:
--   - empty: a macro, a key or a style loses all its code;
--   - always-true, always-false: a conditional takes the same branch each time. This also covers the branches that have no code, which can have no probe;
--   - delete: a key of a list, a statement or a sign goes away;
--   - change: a number, a comparison, a direction, or a macro that has a twin, such as \pgf@x and \pgf@y;
--   - token: a single token, a group or a space goes away. There are many of these, so the report lists them apart.
-- The report shows them as wdiff does: [-what goes away-] and {+what takes its place+}.
--
-- NOTE: some mutants change nothing that a test could notice. dev/mutation-known.txt lists them with the reasons, and the report leaves them out.
-- NOTE: with GAPS=1 in the environment, only the mutants that no test noticed the last time get a new run, without the ones of that list. This is quick, and right as long as the tests only grow and src/ stays the same.
-- NOTE: there are thousands of mutants, so the runs start from a format of our own, made with \dump, where LaTeX and TikZ are already loaded. A run then takes a third of the usual time, about 0.1 seconds for a small test. The mutants of the files that load TikZ don't use this format, since it would hide them. The logs must be the same as the .tlg files before anything is broken, so the shortcut changes nothing.
-- NOTE: don't set TEXMF, as the flake does for the past TeX Lives: TeX then searches the disk instead of its index, and each run takes 10 times longer.
--
-- NOTE: the probes of dev/coverage.lua give the tests that reach each place. Code that no test runs needs no mutant to show that no test checks it, so the report counts it apart. Code without a probe gets all the tests that load its file.
-- NOTE: a mutant can make TeX loop forever, so each run has a limit of processor time, which does not depend on how busy the computer is. A test that hits the limit has noticed the mutant.

local mutation = {}

local coverage = dofile("dev/coverage.lua")

local known_file = "dev/mutation-known.txt"
local results_file = "mutants.tsv"

-- The seconds of processor time, and the blocks of 512 bytes in a file, that a run can use.
local time_limit, size_limit = 4, 20000

-- The mutants that a worker takes at a time.
local batch_size = 10

local function read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("a")
  f:close()
  return s
end

local function write(path, s)
  local f = assert(io.open(path, "wb"))
  f:write(s)
  f:close()
end

-- Write a table of strings, numbers, booleans and tables, to load it with dofile.
local function dump(path, value)
  local out = {}
  local function put(v)
    if type(v) == "table" then
      out[#out + 1] = "{"
      for key, item in pairs(v) do
        out[#out + 1] = type(key) == "number" and "[" .. key .. "]=" or string.format("[%q]=", key)
        put(item)
        out[#out + 1] = ",\n"
      end
      out[#out + 1] = "}"
    else
      out[#out + 1] = type(v) == "string" and string.format("%q", v) or tostring(v)
    end
  end
  put(value)
  write(path, "return " .. table.concat(out) .. "\n")
end

local function set(list)
  local s = {}
  for _, v in ipairs(list) do s[v] = true end
  return s
end

--==[ The mutants ]==--

local definers = set({ "def", "gdef", "edef", "xdef" })

-- The commands that take a list of keys, with the number of the argument that has it.
local key_readers = { pgfkeys = 1, pgfkeysalso = 1, tikzset = 1, pgfqkeys = 2 }

-- Words of keys and values, and the parts of the names of macros that have a twin. Each goes both ways.
local function twins(list)
  local t = {}
  for _, pair in ipairs(list) do t[pair[1]], t[pair[2]] = pair[2], pair[1] end
  return t
end
local word_twins = twins({ { "north", "south" }, { "east", "west" }, { "left", "right" }, { "above", "below" }, { "horizontal", "vertical" }, { "white", "black" }, { "name", "alias" }, { "begin", "end" }, { "row", "column" }, { "xshift", "yshift" } })
local name_twins = {
  { "true$", "false" }, { "false$", "true" },
  { "FstSrc", "LstTar" }, { "LstTar", "FstSrc" },
  { "Source", "Target" }, { "Target", "Source" }, { "DerefSrc", "DerefTar" }, { "DerefTar", "DerefSrc" },
  { "Cur", "Prv" }, { "Prv", "Cur" }, { "Alias", "Saila" }, { "Saila", "Alias" },
  { "GlobalLabel", "GlobalEdge" }, { "GlobalEdge", "GlobalLabel" },
  { "RowOpt", "ColOpt" }, { "ColOpt", "RowOpt" }, { "OptTok$", "GrpTok" }, { "GrpTok$", "OptTok" }, { "CelOpt", "CelCnt" }, { "CelCnt", "CelOpt" },
  { "Hard", "Soft" }, { "Soft", "Hard" }, { "Leading", "Trailing" }, { "Trailing", "Leading" },
  { "^southwest$", "northeast" }, { "^northeast$", "southwest" },
  { "@x(%l?)$", "@y%1" }, { "@y(%l?)$", "@x%1" },
}

-- The branches that need another flavour of TeX than LaTeX on pdfTeX, and the conditionals that choose them.
-- NOTE: ConTeXt also takes the branch for LuaTeX.
local flavour_of = {
  ["T branch of \\ifConTeXt"] = "context",
  ["T branch of \\ifdefined\\contextversion"] = "context",
  ["F branch of \\ifx\\csname starttext\\endcsname\\relax"] = "context",
  ["T branch of \\pgfutil@ifluatex"] = "luatex",
  ["\\ifConTeXt"] = "context",
  ["\\ifdefined\\contextversion"] = "context",
  ["\\ifx\\csname starttext\\endcsname\\relax"] = "context",
  ["\\pgfutil@ifluatex"] = "luatex",
}

-- All the mutants of one file, as the ranges of its source and what to put there. `f` comes from coverage.instrument, and `names` has all the control sequences of the package.
local function mutants_of(f, names)
  local src, toks, m = f.src, f.toks, f.braces
  local mutants, seen = {}, {}

  local function after(k) return m[k] and m[k] > k and m[k] + 1 or k + 1 end
  local function last_of(k) return m[k] and m[k] > k and m[k] or k end

  -- The smallest place with a probe around a range, and the smallest place of any kind, to say where it is.
  local function around(from, to, probed)
    local best
    for _, p in ipairs(f.places) do
      if p.kind ~= "groups" and p.kind ~= "condition" and p.from <= from and to <= p.to and (p.probe or not probed) and (not best or p.to - p.from < best.to - best.from) then best = p end
    end
    return best
  end

  local function flat(code) return (code:gsub("%%[^\n]*", ""):gsub("%s+", " ")) end

  -- The line of a mutant, with a mark on what it changes.
  local function excerpt(from, to, text)
    local old, room = flat(src:sub(from, to - 1)), 45
    if #old > 2 * room then old = old:sub(1, room) .. " ... " .. old:sub(-room) end
    local first, last = from, to
    while src:sub(first - 1, first - 1):match("[^\n]") do first = first - 1 end
    while src:sub(last, last):match("[^\n]") do last = last + 1 end
    local before, behind = src:sub(first, from - 1):gsub("^%s+", ""), flat(src:sub(to, last - 1))
    if #before > room then before = "..." .. before:sub(-room) end
    if #behind > room then behind = behind:sub(1, room) .. "..." end
    return before .. "[-" .. old .. "-]" .. (text ~= "" and "{+" .. text .. "+}" or "") .. behind
  end

  local function add(op, from, to, text, line, what)
    local old = src:sub(from, to - 1)
    what = what or excerpt(from, to, text)
    -- Keep the numbers of the lines, since TeX prints them in its errors.
    local _, lines = old:gsub("\n", "")
    local _, kept = text:gsub("\n", "")
    text = text .. ("%\n"):rep(lines - kept)
    -- Keep the tokens around it apart.
    local follows = text ~= "" and text or src:sub(to, to)
    if src:sub(1, from - 1):match("\\[%a@]+$") and follows:match("^[%a@]") then text = " " .. text end
    local id = from .. ":" .. to .. ":" .. text
    if text == old or seen[id] then return end
    seen[id] = true
    local probe, where = around(from, to, true), nil
    for _, p in ipairs(f.places) do
      if (p.kind == "macro" or p.kind == "key") and p.from <= from and to <= p.to and (not where or p.to - p.from < where.to - where.from) then where = p end
    end
    local flavour, condition
    for _, p in ipairs(f.places) do
      if p.from <= from and to <= p.to then
        flavour = flavour or flavour_of[p.name]
        -- NOTE: all the flavours read the condition itself.
        condition = condition or p.kind == "condition" and flavour_of[p.name] ~= nil
        -- NOTE: the probes run on LuaTeX, so they don't see this branch.
        if p.name == "F branch of \\pgfutil@ifluatex" then probe = nil end
      end
    end
    mutants[#mutants + 1] = {
      file = f.file, library = f.library, op = op, what = what, line = line, from = from, to = to, text = text,
      where = where and where.name or "",
      probe = probe and probe.probe or 0,
      flavour = flavour, both = condition,
    }
  end

  -- What the other mutants cover, so that the ones for single tokens leave it out.
  local skip = {}

  -- Definitions: no single token of \def\name.
  for k, t in ipairs(toks) do
    if t.kind == "cs" and definers[t.text] then
      skip[k] = true
      skip[k + 1] = true
      if toks[k + 1].text == "csname" then
        local j = k + 1
        while toks[j].text ~= "endcsname" do j = j + 1; skip[j] = true end
      end
    elseif t.kind == "cs" and (coverage.is_if(t.text) or t.text == "else" or t.text == "fi" or t.text == "newif") then
      skip[k] = true
    elseif t.text == "=" and toks[k - 1] and toks[k - 1].kind ~= "ch" or t.text == "=" and src:sub(1, t.s - 1):match("`\\?.$") then
      -- NOTE: TeX doesn't need the = of an assignment.
      skip[k] = true
    elseif t.kind == "bg" and m[k] == k + 1 then
      skip[k] = true
    end
    if t.kind == "bg" then
      for _, p in ipairs(f.places) do
        if p.from == t.e and p.to == toks[m[k]].s and p.kind ~= "groups" and p.kind ~= "condition" then skip[k] = true end
      end
    end
  end

  -- Lists of keys.
  local lists = {}
  for _, p in ipairs(f.places) do
    if p.style then lists[p.style] = true end
  end
  for k, t in ipairs(toks) do
    local number = t.kind == "cs" and key_readers[t.text]
    if number then
      local j = k + 1
      for _ = 2, number do j = after(j) end
      if toks[j] and toks[j].kind == "bg" then lists[j] = true end
    end
  end

  -- Empty: macros and keys.
  for _, p in ipairs(f.places) do
    if (p.kind == "macro" or p.kind == "key") and p.to > p.from then add("empty", p.from, p.to, "", p.line, p.name) end
  end

  -- Conditionals: the same branch each time.
  for _, p in ipairs(f.places) do
    if p.kind == "condition" then
      add("always-true", p.from, p.to, "\\iftrue ", p.line, p.name)
      add("always-false", p.from, p.to, "\\iffalse ", p.line, p.name)
    elseif p.kind == "groups" then
      add("always-true", p.F[1], p.F[2], src:sub(p.T[1], p.T[2] - 1), p.line, p.name)
      add("always-false", p.T[1], p.T[2], src:sub(p.F[1], p.F[2] - 1), p.line, p.name)
    end
  end

  -- Keys: delete each one from its list.
  for open in pairs(lists) do
    local first = open + 1
    while first < m[open] do
      local k, equals = first, nil
      while k < m[open] and toks[k].text ~= "," do
        if toks[k].text == "=" and not equals then equals = k end
        k = after(k)
      end
      if k > first then
        local comma = k < m[open]
        add("delete", toks[first].s, comma and toks[k].e or toks[k - 1].e, "", toks[first].line)
        for j = first, equals or k do skip[j] = true end
      end
      skip[k] = true
      first = k + 1
    end
  end

  -- Statements: delete each one from the groups that have more than one line. A statement ends with its line, unless a group or a conditional goes on.
  local function statements(first, last)
    local k, found = first, {}
    while k <= last do
      local start, depth, stop = k, 0, nil
      repeat
        local t = toks[k]
        if t.kind == "cs" and coverage.is_if(t.text) and not (toks[k - 1] and (toks[k - 1].text == "newif" or toks[k - 1].text == "let" or toks[k - 1].text == "ifx")) then depth = depth + 1 end
        if t.kind == "cs" and t.text == "fi" then depth = depth - 1 end
        stop = last_of(k)
        k = stop + 1
      until k > last or (toks[k].line > toks[stop].line and depth <= 0 and toks[k].kind ~= "bg")
      found[#found + 1] = { start, stop }
    end
    for _, s in ipairs(found) do
      local t = toks[s[1]]
      if #found > 1 and not (t.kind == "cs" and definers[t.text]) then
        add("delete", t.s, toks[s[2]].e, "", t.line)
      end
    end
  end
  statements(1, #toks)
  for k, t in ipairs(toks) do
    if t.kind == "bg" and not lists[k] and toks[m[k]].line > t.line and m[k] > k + 1 then statements(k + 1, m[k] - 1) end
  end

  -- Numbers, signs, comparisons, directions and twins.
  for k, t in ipairs(toks) do
    local before = toks[k - 1]
    local touches = before and before.e == t.s
    if t.kind == "ch" and not skip[k] then
      if t.text:match("[%d.]") and not (touches and before.kind == "ch" and before.text:match("[%w.]")) then
        local number = src:match("^%d*%.?%d*", t.s)
        if tonumber(number) then
          add("change", t.s, t.s + #number, string.format(number:find("%.") and "%.14g" or "%d", tonumber(number) + 1), t.line)
        end
      elseif t.text == "-" and toks[k + 1] and toks[k + 1].s == t.e and (toks[k + 1].kind ~= "ch" or toks[k + 1].text:match("[%d.(]")) and not (touches and before.kind ~= "ch") then
        add("delete", t.s, t.e, "", t.line)
      elseif (t.text == "<" or t.text == ">") and touches and toks[k + 1].kind == "cs" then
        add("change", t.s, t.e, t.text == "<" and ">" or "<", t.line)
      elseif t.text:match("%a") and not (touches and before.kind == "ch" and before.text:match("%w")) then
        local word = src:match("^%a+", t.s)
        if word_twins[word] then add("change", t.s, t.s + #word, word_twins[word], t.line) end
      end
    elseif t.kind == "cs" and not skip[k] then
      for _, pair in ipairs(name_twins) do
        local twin, n = t.text:gsub(pair[1], pair[2])
        if n > 0 and (names[twin] or twin:match("^pgf@")) then
          add("change", t.s, t.e, "\\" .. twin, t.line)
        end
      end
    end
  end

  -- Single tokens: words, macros, parameters, groups and spaces.
  local k = 1
  while k <= #toks do
    local t = toks[k]
    local last = k
    if t.kind == "ch" and t.text:match("[%w.]") then
      while toks[last + 1] and toks[last + 1].kind == "ch" and toks[last + 1].text:match("[%w.]") and toks[last + 1].s == toks[last].e do last = last + 1 end
    end
    if not skip[k] and t.kind ~= "eg" then
      add("token", t.s, toks[last_of(last)].e, "", t.line)
    end
    local e, following = toks[last].e, toks[last + 1]
    if following and following.line == toks[last].line and following.s > e and t.kind ~= "cs" and not skip[last] and not skip[last + 1] then
      add("token", e, following.s, "", t.line)
    end
    k = last + 1
  end

  return mutants
end

--==[ The runs of TeX ]==--

-- The folders of the runs, as whole paths.
local function root() return lfs.currentdir() .. "/" .. testdir:gsub("^%./", "") end

local settings = "TEXINPUTS=.: LUAINPUTS=.: SOURCE_DATE_EPOCH=1463734800 FORCE_SOURCE_DATE=1 max_print_line=9999 error_line=79 half_error_line=50"

-- The flavours of TeX that run the mutants. `engine` is the name that the .tlg files use.
-- NOTE: `preloaded` is the one that runs almost all of them. `latex` and `plain` are for the files that load TikZ.
local flavours = {
  preloaded = { engine = "pdftex", binary = "pdftex", format = "./preloaded" },
  latex = { engine = "pdftex", binary = "pdftex", format = "pdflatex" },
  plain = { engine = "pdftex", binary = "pdftex", format = "pdftex", config = "config-tex.lua" },
  lualatex = { engine = "luatex", binary = "luahbtex", format = "lualatex" },
  context = { engine = "luametatex", binary = "context", config = "config-context.lua" },
}

-- NOTE: as in config-context.lua, ConTeXt gets a tree of its own for its format and its file database, so the tree of the user makes no difference.
local function context_tree() return "TEXMFVAR='" .. root() .. "/texmf-var' " end

-- The command that runs a test.
local function command(flavour, dir, test, options)
  local f = flavours[flavour]
  local run
  if flavour == "context" then
    run = context_tree() .. f.binary .. " --nonstopmode " .. test .. ".lvt"
  else
    run = f.binary .. " --fmt=" .. f.format .. " -interaction=nonstopmode " .. (options or "") .. " -jobname=" .. test .. " '\\input " .. test .. ".lvt'"
  end
  return "exec 2> /dev/null; cd '" .. dir .. "' && rm -f " .. test .. ".log && ulimit -t " .. (flavour == "context" and 30 or time_limit) .. " -f " .. size_limit .. " && " .. settings .. " " .. run .. " > /dev/null 2>&1"
end

-- What l3build would compare with the .tlg file of a test, or nil if TeX had to be stopped. `code` is the exit status.
local function result(flavour, dir, test, code, reference)
  -- NOTE: the shell reports a signal as 128 and its number.
  if code > 128 then return nil, "stopped" end
  local log = dir .. "/" .. test .. ".log"
  if not lfs.isfile(log) then return nil, "no log" end
  if reference and lfs.attributes(log, "size") > 20 * #reference + 1000000 then return nil, "long log" end
  rewrite_log(log, log .. ".new", flavours[flavour].engine, { code })
  return read(log .. ".new")
end

local function run(flavour, dir, test, reference)
  -- NOTE: texlua gives the status as wait(2) does.
  local status = os.execute(command(flavour, dir, test))
  return result(flavour, dir, test, status & 0x7F ~= 0 and 129 or status >> 8, reference)
end

-- Run shell commands, some at a time, and wait for all of them.
local function together(commands, jobs)
  local lists = {}
  for i, c in ipairs(commands) do
    local n = (i - 1) % jobs + 1
    lists[n] = (lists[n] or "") .. "(" .. c .. ")\n"
  end
  local pipes = {}
  for i, l in ipairs(lists) do
    local script = root() .. "/together-" .. i .. ".sh"
    write(script, l)
    pipes[i] = io.popen("nice -n 5 sh '" .. script .. "'")
  end
  for _, p in ipairs(pipes) do
    local out = p:read("a")
    if out ~= "" then io.write(out) end
    p:close()
  end
end

local function files_of(dir)
  local list = {}
  for name in lfs.dir(dir) do
    if lfs.isfile(dir .. "/" .. name) then list[#list + 1] = name end
  end
  table.sort(list)
  return list
end

local function copy(from, to, names)
  for _, name in ipairs(names or files_of(from)) do write(to .. "/" .. name, read(from .. "/" .. name)) end
end

-- The tests that a configuration leaves out, since they are for other formats.
local function excluded(config)
  local settings = {}
  assert(loadfile(config, "t", settings))()
  return set(settings.excludetests or {})
end

-- The .tlg file of a test for an engine, as l3build chooses it, or nil if it has none.
local function tlg(test, engine)
  for _, name in ipairs({ test .. "." .. engine .. ".tlg", test .. ".tlg" }) do
    if lfs.isfile(testfiledir .. "/" .. name) then return read(testfiledir .. "/" .. name) end
  end
end

-- The files that a test read, from the list that -recorder writes.
local function inputs(dir, test)
  local list = {}
  for l in io.lines(dir .. "/" .. test .. ".fls") do
    list[#list + 1] = l:match("^INPUT %.?/?([^/]*)$")
  end
  return list
end

-- Makes a folder for each flavour, with all that its runs need. Returns the tests that reach each probe, and those that load each file in each flavour.
local function prepare(found, wanted, tests, tests_of, jobs)
  local commands = {}

  -- The probes, on LuaTeX.
  local probes = root() .. "/probes"
  for _, test in ipairs(tests) do commands[#commands + 1] = command("lualatex", probes, test) end

  for _, name in ipairs(wanted) do
    local dir = root() .. "/" .. name
    lfs.mkdir(dir)
    copy(sourcefiledir, dir)
    copy(testfiledir .. "/support", dir)
    for _, test in ipairs(tests_of[name]) do copy(testfiledir, dir, { test .. ".lvt" }) end
  end

  if lfs.isdir(root() .. "/preloaded") then
    local dir = root() .. "/preloaded"
    write(dir .. "/preloaded.tex", "\\input cd-test.tex\\relax\n\\USE{tikz}\n\\dump\n")
    os.execute("cd '" .. dir .. "' && " .. settings .. " pdftex -ini -interaction=nonstopmode -jobname=preloaded '&pdflatex' preloaded.tex > /dev/null 2>&1")
    assert(lfs.isfile(dir .. "/preloaded.fmt"), "the format with TikZ does not work: see " .. dir .. "/preloaded.log")
    -- NOTE: the format has all of cd-test.tex, so what is left is to load TikZ no more.
    write(dir .. "/cd-test.tex", "\\let\\REALUSE\\USE\n\\def\\TIKZ{tikz}\n\\def\\USE#1{\\def\\USED{#1}\\ifx\\USED\\TIKZ\\else\\REALUSE{#1}\\fi}\n")
  end
  for _, name in ipairs(wanted) do
    if name == "context" then
      os.execute("(" .. context_tree() .. "mtxrun --generate && " .. context_tree() .. "context --make) > '" .. root() .. "/context.log' 2>&1")
    end
    if name ~= "lualatex" and name ~= "context" then
      for _, test in ipairs(tests_of[name]) do commands[#commands + 1] = command(name, root() .. "/" .. name, test, "-recorder") end
    end
  end
  together(commands, jobs)

  local own = {}
  for _, f in ipairs(found) do own[f.file] = true end
  local loads, reach = {}, {}
  for _, name in ipairs(wanted) do
    -- NOTE: the other engines have no -recorder, but they load the same libraries. ConTeXt loads its module in the test of the package only.
    local like = flavours[name].engine == "pdftex" and name or "preloaded"
    loads[name] = { ["t-commutative-diagrams.tex"] = name == "context" and { package = true } or nil }
    for _, test in ipairs(tests_of[name]) do
      for _, file in ipairs(inputs(root() .. "/" .. like, test)) do
        if own[file] then
          loads[name][file] = loads[name][file] or {}
          loads[name][file][test] = true
        end
      end
    end
  end
  assert(lfs.isfile(probes .. "/coverage.hits"), "the tests with probes did not run: see the logs in " .. probes)
  for l in io.lines(probes .. "/coverage.hits") do
    local test, id = l:match("^(%S+) (%d+)$")
    if test then
      id = tonumber(id)
      reach[id] = reach[id] or {}
      reach[id][test] = true
    end
  end
  return reach, loads
end

-- One of the processes that run the mutants.
function mutation.worker(number)
  local plan = dofile(root() .. "/plan.lua")
  local out = assert(io.open(root() .. "/results-" .. number, "w"))
  local dirs, sources = {}, {}
  for _, name in ipairs(plan.flavours) do
    dirs[name] = root() .. "/worker-" .. number .. "-" .. name
    lfs.mkdir(dirs[name])
    copy(root() .. "/" .. name, dirs[name])
  end

  local function noticed(mutant)
    for _, r in ipairs(mutant.runs) do
      local reference = plan.references[r.flavour][r.test]
      local log, why = run(r.flavour, dirs[r.flavour], r.test, reference)
      if log ~= reference then return r, why or "another log" end
    end
  end

  -- NOTE: the mutants leave files behind, such as .aux files. If these changed a log, the tests would seem to notice all the mutants that follow. So at the end, the tests that noticed something run again on the package as it is, in the same folders.
  local used = {}

  -- NOTE: only one process can make a folder, so this shares out the mutants with no lock.
  for batch = 1, math.ceil(#plan.mutants / batch_size) do
    if lfs.mkdir(root() .. "/batches/" .. batch) then
      for id = (batch - 1) * batch_size + 1, math.min(batch * batch_size, #plan.mutants) do
        local mutant = plan.mutants[id]
        if #mutant.runs > 0 then
          sources[mutant.file] = sources[mutant.file] or read(sourcefiledir .. "/" .. mutant.file)
          local src = sources[mutant.file]
          local broken = src:sub(1, mutant.from - 1) .. mutant.text .. src:sub(mutant.to)
          for _, dir in pairs(dirs) do write(dir .. "/" .. mutant.file, broken) end
          local by, why = noticed(mutant)
          for _, dir in pairs(dirs) do write(dir .. "/" .. mutant.file, src) end
          if by then used[by.flavour .. " " .. by.test] = by end
          out:write(id, "\t", by and by.test or "", "\t", why or "", "\n")
          out:flush()
        end
      end
    end
  end
  for _, r in pairs(used) do
    if run(r.flavour, dirs[r.flavour], r.test) ~= plan.references[r.flavour][r.test] then
      out:write("unsound\t", r.test, "\t", r.flavour, "\n")
    end
  end
  out:write("done\t\t\n")
  out:close()
  return 0
end

--==[ The report ]==--

-- The mutants that change nothing, from dev/mutation-known.txt. Each line has the number of mutants that it covers, a library, what was done to it, and the changed line, as in the report but with no number. In all of them, * stands for any text.
-- NOTE: with the number, a new mutant that survives can't hide behind the reason of the others.
local function read_known()
  local list = {}
  if lfs.isfile(known_file) then
    for l in io.lines(known_file) do
      local count, library, op, what = l:match("^(%d+)%s+(%S+)%s+(%S+)%s+(.-)%s*$")
      if count then
        local entry = { count = tonumber(count), used = 0, line = l, patterns = {} }
        for i, part in ipairs({ library, op, what }) do
          entry.patterns[i] = "^" .. part:gsub("[%^%$%(%)%%%.%[%]%+%-%?]", "%%%0"):gsub("%*", ".*") .. "$"
        end
        list[#list + 1] = entry
      end
    end
  end
  return list
end

-- Whether the list has a mutant that survived. It counts it for the first line that matches.
local function is_known(list, x)
  for _, e in ipairs(list) do
    if x.library:match(e.patterns[1]) and x.op:match(e.patterns[2]) and x.what:match(e.patterns[3]) then
      e.used = e.used + 1
      return e.used <= e.count
    end
  end
  return false
end

local statuses = { "noticed", "survived", "idle", "known" }

local function report(mutants, stale)
  local lines, counts, order = {}, {}, {}
  local function count(name, x)
    if not counts[name] then
      counts[name] = {}
      for _, level in ipairs({ "code", "token" }) do
        counts[name][level] = {}
        for _, status in ipairs(statuses) do counts[name][level][status] = 0 end
      end
    end
    local c = counts[name][x.op == "token" and "token" or "code"]
    c[x.status] = c[x.status] + 1
  end
  for _, x in ipairs(mutants) do
    if order[#order] ~= x.library then order[#order + 1] = x.library end
    count(x.library, x)
    count("all", x)
  end
  order[#order + 1] = "all"
  local function row(...) lines[#lines + 1] = (string.format("%-26s" .. (" %8s"):rep(4) .. "   " .. (" %8s"):rep(4), ...):gsub("%s+$", "")) end
  row("Mutants of the code", "", "", "", "", "and of single tokens", "", "", "")
  row("", "noticed", "survived", "not run", "known", "noticed", "survived", "not run", "known")
  for _, name in ipairs(order) do
    local c, t = counts[name].code, counts[name].token
    row("  " .. name, c.noticed, c.survived, c.idle, c.known, t.noticed, t.survived, t.idle, t.known)
  end

  local function list(title, matches)
    local n = #lines
    for _, x in ipairs(mutants) do
      if matches(x) then
        local where = x.where ~= "" and x.where ~= x.what and "   in " .. x.where or ""
        lines[#lines + 1] = string.format("  %-14s  %-12s  %s%s", x.library .. ":" .. x.line, x.op, x.what, where)
      end
    end
    if #lines > n then table.insert(lines, n + 1, "\n" .. title) end
  end
  list("No test notices these mutants (library:line, what was done to it, the line, where):", function(x) return x.status == "survived" and x.op ~= "token" end)
  list("No test notices that these single tokens are missing:", function(x) return x.status == "survived" and x.op == "token" end)
  if #stale > 0 then
    lines[#lines + 1] = "\nThese lines of " .. known_file .. " have another number of mutants that survive:"
    for _, e in ipairs(stale) do lines[#lines + 1] = "  " .. e.used .. " and not " .. e.line end
  end
  lines[#lines + 1] = "\nnot run: `nix run .#coverage` lists the code that no test runs. known: " .. known_file .. " has the mutants that change nothing."
  return table.concat(lines, "\n") .. "\n"
end

-- `names` are the libraries to break, or all of them.
function mutation.main(names)
  local jobs = tonumber(os.getenv("JOBS")) or 6
  local started = os.time()
  -- NOTE: l3build empties testdir, so what is for the next time goes next to it.
  local noticed_file = testdir .. "-noticed.lua"
  local noticed = lfs.isfile(noticed_file) and dofile(noticed_file) or {}
  if cleandir(testdir) ~= 0 then return 1 end
  lfs.mkdir(root() .. "/batches")
  lfs.mkdir(root() .. "/probes")

  local tests = {}
  for name in lfs.dir(testfiledir) do
    local test = name:match("^(.*)%.lvt$")
    if test then tests[#tests + 1] = test end
  end
  table.sort(tests)

  -- The package with the probes, and the mutants.
  local found = {}
  local probes = root() .. "/probes"
  copy(sourcefiledir, probes)
  coverage.instrument(sourcefiledir, probes, found)
  copy(testfiledir .. "/support", probes)
  for _, test in ipairs(tests) do copy(testfiledir, probes, { test .. ".lvt" }) end

  local all_names = {}
  for _, f in ipairs(found) do
    for _, t in ipairs(f.toks) do
      if t.kind == "cs" then all_names[t.text] = true end
    end
  end
  local chosen = names and next(names) and set(names)
  local mutants, wanted = {}, { "preloaded" }
  for _, f in ipairs(found) do
    if not chosen or chosen[f.library] then
      -- NOTE: these files load TikZ, or are for one format only.
      local home = f.file:match("%.sty$") and "latex" or f.file == "commutative-diagrams.tex" and "plain" or f.file:match("^t%-") and "context" or "preloaded"
      local sum = md5.sumhexa(f.src)
      if not noticed[f.file] or noticed[f.file].sum ~= sum or not os.getenv("GAPS") then noticed[f.file] = { sum = sum } end
      for _, x in ipairs(mutants_of(f, all_names)) do
        x.key = x.from .. ":" .. x.to .. ":" .. x.text
        x.flavours = {}
        if not x.flavour or x.both then x.flavours[1] = home end
        if x.flavour == "luatex" then table.insert(x.flavours, "lualatex") end
        -- NOTE: ConTeXt is slow, so it runs last, on what the others did not notice.
        if home == "preloaded" and not x.flavour or x.flavour then table.insert(x.flavours, "context") end
        mutants[#mutants + 1] = x
      end
    end
  end
  local others = set(wanted)
  for _, x in ipairs(mutants) do
    for _, name in ipairs(x.flavours) do
      if not others[name] then
        others[name] = true
        wanted[#wanted + 1] = name
      end
    end
  end

  local tests_of = {}
  for _, name in ipairs(wanted) do
    local out = flavours[name].config and excluded(flavours[name].config) or {}
    tests_of[name] = {}
    for _, test in ipairs(tests) do
      if not out[test] then table.insert(tests_of[name], test) end
    end
  end

  print("Running the tests as they are, with " .. table.concat(wanted, ", "))
  local reach, loads = prepare(found, wanted, tests, tests_of, jobs)

  -- The logs before anything is broken, from the same runs that the mutants get. They must be the .tlg files.
  local references, times, wrong, commands = {}, {}, 0, {}
  for _, name in ipairs(wanted) do
    for _, test in ipairs(tests_of[name]) do
      local dir = root() .. "/" .. name
      commands[#commands + 1] = "(" .. command(name, dir, test) .. "); echo $? > '" .. dir .. "/" .. test .. ".status'"
    end
  end
  together(commands, jobs)
  for _, name in ipairs(wanted) do
    references[name] = {}
    for _, test in ipairs(tests_of[name]) do
      local dir = root() .. "/" .. name
      local log = result(name, dir, test, tonumber(read(dir .. "/" .. test .. ".status")))
      references[name][test] = tlg(test, flavours[name].engine)
      if log ~= references[name][test] or not log then
        print("  The log of " .. test .. " with " .. name .. (references[name][test] and " is not its .tlg file." or " has no .tlg file: save it first."))
        wrong = wrong + 1
      end
    end
  end
  -- NOTE: the time of a test is only for the order of the runs, so one flavour is enough.
  for _, test in ipairs(tests) do
    local clock = os.gettimeofday()
    run("preloaded", root() .. "/preloaded", test)
    times[test] = os.gettimeofday() - clock
  end
  if wrong > 0 then return 1 end

  local known = read_known()
  for _, x in ipairs(mutants) do
    x.runs = {}
    for _, name in ipairs(x.flavours) do
      -- NOTE: the probes ran on LuaTeX, so they say nothing of the code for other flavours.
      local reached = x.probe > 0 and x.flavour ~= "context" and (reach[x.probe] or {}) or loads[name][x.file] or {}
      local list = {}
      for test in pairs(reached) do
        if references[name][test] then list[#list + 1] = test end
      end
      -- The tests of this library first, then the fastest ones.
      local function cost(test) return (test:sub(1, #x.library) == x.library and 0 or 100) + times[test] end
      table.sort(list, function(a, b) return cost(a) < cost(b) end)
      for _, test in ipairs(list) do x.runs[#x.runs + 1] = { flavour = name, test = test } end
    end
    x.status = #x.runs == 0 and "idle" or "lost"
    if noticed[x.file][x.key] then x.status, x.runs = "noticed", {} end
    if os.getenv("GAPS") and x.status == "lost" and is_known(known, x) then x.status, x.runs = "known", {} end
  end

  dump(root() .. "/plan.lua", { mutants = mutants, references = references, flavours = wanted })
  local n = 0
  for _, x in ipairs(mutants) do n = n + (x.status == "lost" and 1 or 0) end
  print("Running the tests on " .. n .. " of " .. #mutants .. " mutants, " .. jobs .. " at a time")
  commands = {}
  for i = 1, jobs do commands[i] = "MUTATION_WORKER=" .. i .. " l3build check -c config-mutation > '" .. root() .. "/worker-" .. i .. ".log' 2>&1" end
  together(commands, jobs)

  local finished = 0
  for i = 1, jobs do
    for l in io.lines(root() .. "/results-" .. i) do
      local id, test, why = l:match("^(%w+)\t([^\t]*)\t([^\t]*)$")
      assert(id ~= "unsound", test .. " with " .. why .. " has another log after the mutants, on the package as it is, so the results mean nothing")
      if id == "done" then
        finished = finished + 1
        break
      end
      local x = mutants[tonumber(id)]
      x.status, x.test, x.why = test == "" and "survived" or "noticed", test, why
      if x.status == "noticed" then noticed[x.file][x.key] = true end
    end
  end
  assert(finished == jobs, "a process stopped before its end: see worker-*.log in " .. testdir)
  dump(noticed_file, noticed)
  -- NOTE: in the order of the mutants, and not of the results, so that the same ones are over the number each time.
  local wrong_counts = {}
  if not os.getenv("GAPS") then
    for _, x in ipairs(mutants) do
      if x.status == "survived" and is_known(known, x) then x.status = "known" end
    end
    for _, e in ipairs(known) do
      if e.used ~= e.count and not chosen then wrong_counts[#wrong_counts + 1] = e end
    end
  end
  local rows = {}
  for i, x in ipairs(mutants) do
    assert(x.status ~= "lost", "a mutant has no result, so a process stopped: see worker-*.log in " .. testdir)
    rows[i] = table.concat({ x.library, x.line, x.status, x.op, x.what:gsub("[\t\n]", " "), x.where, x.test or "", x.why or "", #x.runs }, "\t")
  end
  write(root() .. "/" .. results_file, table.concat(rows, "\n") .. "\n")
  local text = report(mutants, wrong_counts)
  write(root() .. "/mutation.txt", text)
  print("\n" .. text)
  print("This report is also in " .. testdir .. "/mutation.txt. It took " .. os.time() - started .. " seconds.")
  return 0
end

return mutation
