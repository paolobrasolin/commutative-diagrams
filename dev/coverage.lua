-- Measures which code of the package the regression tests run: `l3build check -c config-coverage` loads it (see config-coverage.lua).
--
-- `instrument` puts a probe, `\directlua{kDCoverage(<n>)}`, in the copy of the package that the tests read, in these places:
--   - macros: at the start of the code of each \def and \edef, also inside other macros, and of each anchor and function of pgf;
--   - branches: at the start of each branch of \if… \else … \fi, and of each brace group after \kDIfNextHardCh, \kDIfNextSoftCh and \pgfkeysifdefined;
--   - keys: at the start of each `.code` and `.style`, also with arguments, and of what `.append`, `.prefix` and `.add` put in a key. In a style, the probe is a key too: `/utils/exec`.
-- \directlua is expandable and expands to nothing, so a probe is safe in expandable code too.
-- Each probe writes its number to coverage.hits the first time that it runs in a test.
-- `report` then lists the probes that no test ran, with their lines in src/. The probes add no lines, so the copy has the same ones.
--
-- NOTE: the alternative was to leave the package alone and read a trace. \tracingmacros names the macros that run, but not where they come from: many here are called \kDAct. The trace names no key, and it can't place a branch in the source. It also goes to the log, so it needs a second run of each test. Probes have none of these problems, and the .tlg files show that they do no harm.
--
-- NOTE: some code has no probe. The report lists it, so that it doesn't hide in the totals:
--   - macros that the package reads as data: it compares them with \ifx, reads their \meaning, or expands them one time, so a probe would become part of the data. The scanner finds them by how the sources use them (see `find_data`);
--   - definitions whose code is not in the same place, and constructs that the scanner can't read;
--   - macros, keys and branches with no code, such as a conditional without \else.
-- NOTE: some code can't run here, since it is for ConTeXt or for other engines (see `elsewhere`). The report lists it apart, and leaves it out of the totals.
-- NOTE: the code outside macros and keys has no probe, apart from its branches: it runs when TeX reads the file.
-- NOTE: a macro with two names, as after \let, has one probe.
-- NOTE: a probe that ran shows that a test ran its code, not that a .tlg checks what the code does.

local coverage = {}

local probe_file = "coverage-probe.lua"
local probes_file = "coverage-probes.tsv"
local skipped_file = "coverage-skipped.tsv"
local hits_file = "coverage.hits"
local report_file = "coverage.txt"

-- The code of each probe: it records the number of the probe, with the name of the test.
local probe_code = [[
local seen = {}
local out = io.open("coverage.hits", "a")
function kDCoverage(n)
  if not seen[n] then
    seen[n] = true
    out:write(tex.jobname, " ", n, "\n")
    out:flush()
  end
end
]]

-- NOTE: a test can load any library alone, so each file loads the code of the probes, if no other did.
local load_probes = "\\directlua{if not kDCoverage then dofile(\"" .. probe_file .. "\") end}"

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

local function set(list)
  local s = {}
  for _, v in ipairs(list) do s[v] = true end
  return s
end

-- Definitions, with what goes before the probe. NOTE: the code of an \edef is expanded when TeX defines the macro, so there the probe has to wait.
local definers = { def = "", gdef = "", edef = "\\noexpand", xdef = "\\noexpand" }

-- Commands of pgf that take code, with the number of the argument that has it.
local code_arguments = { anchor = 2, anchorborder = 1, pgfmathdeclarefunction = 3 }

-- Conditionals with a brace group for each branch, after one argument.
local group_conditionals = set({ "kDIfNextHardCh", "kDIfNextSoftCh", "pgfutil@ifnextchar", "pgfkeysifdefined" })

-- What the scanner can't read, but knows that it holds code. The package has none of these now: if it gets one, the report says so.
local unread_definers = set({ "newcommand", "renewcommand", "providecommand", "DeclareRobustCommand", "NewDocumentCommand", "newenvironment", "NewDocumentEnvironment", "pgfkeysdef", "pgfkeysdefargs", "tikzstyle", "savedanchor", "saveddimen", "savedmacro", "backgroundpath", "foregroundpath" })
-- NOTE: any other \if… that has no rule in `condition` is a \newif, or takes no argument.
local unread_conditions = set({ "ifcase", "ifnum", "ifodd", "ifabsnum", "ifabsdim", "ifvoid", "ifhbox", "ifvbox", "ifeof", "ifcsname", "iffontchar" })

local units = set({ "pt", "pc", "in", "bp", "cm", "mm", "dd", "cc", "sp", "em", "ex", "mu" })

local function is_if(text)
  return text:match("^if") or text == "pgfutil@ifluatex"
end

-- The branches that never run with LaTeX on LuaTeX.
local elsewhere = {
  ["\\ifConTeXt"] = "T",
  ["\\ifdefined\\contextversion"] = "T",
  ["\\ifx\\csname starttext\\endcsname\\relax"] = "F",
  ["\\pgfutil@ifluatex"] = "F",
}

-- Handlers of pgfkeys that store code, and those that store keys.
local code_handlers = set({ "code", "append code", "prefix code", "add code" })
local style_handlers = set({ "style", "append style", "prefix style", "add style" })

-- Tokens with the catcodes of the libraries of TikZ: @ is a letter. Spaces and comments are dropped.
local function tokenize(src)
  local toks, i, n, line = {}, 1, #src, 1
  while i <= n do
    local c = src:sub(i, i)
    if c == "%" then
      i = src:find("\n", i, true) or n + 1
    elseif c == "\\" then
      local j = src:match("^[%a@]+()", i + 1) or i + 2
      toks[#toks + 1] = { kind = "cs", text = src:sub(i + 1, j - 1), s = i, e = j, line = line }
      if src:sub(i + 1, i + 1) == "\n" then line = line + 1 end
      i = j
    elseif c:match("%s") then
      if c == "\n" then line = line + 1 end
      i = i + 1
    elseif c == "#" then
      local j = src:match("^#+%d?()", i)
      toks[#toks + 1] = { kind = "par", text = src:sub(i, j - 1), s = i, e = j, line = line }
      i = j
    else
      local kind = (c == "{" and "bg") or (c == "}" and "eg") or "ch"
      toks[#toks + 1] = { kind = kind, text = c, s = i, e = i + 1, line = line }
      i = i + 1
    end
  end
  return toks
end

-- For each brace, the index of its partner. For each token, the index of the brace of the group that it is in (0 outside all groups).
local function match_braces(toks)
  local stack, m, group = {}, {}, {}
  for k, t in ipairs(toks) do
    if t.kind == "eg" then
      local o = assert(table.remove(stack), "unbalanced } on line " .. t.line)
      m[o], m[k] = k, o
    end
    group[k] = stack[#stack] or 0
    if t.kind == "bg" then stack[#stack + 1] = k end
  end
  assert(#stack == 0, "unbalanced {")
  return m, group
end

-- The macros that the sources use as data: with \ifx, with \meaning, or as what \expandafter or `.expand once` expands.
local function find_data(src, toks, data)
  local function add(t)
    if t and t.kind == "cs" then data[t.text] = true end
  end
  for k, t in ipairs(toks) do
    if t.kind == "cs" and t.text == "ifx" then
      add(toks[k + 1])
      add(toks[k + 2])
    elseif t.kind == "cs" and t.text == "meaning" then
      add(toks[k + 1])
    elseif t.kind == "cs" and t.text == "expandafter" and not (toks[k - 1] and toks[k - 1].text == "expandafter") then
      -- NOTE: \expandafter\a\b expands \b, and so do three \expandafter, but two of them expand \a.
      local j = k
      while toks[j].text == "expandafter" do j = j + 1 end
      add((j - k) % 2 == 1 and toks[j + 1] or toks[j])
    elseif t.text == "." then
      local j = src:match("^%.expand once%s*=%s*{()", t.s)
      while j and toks[k].s < j do k = k + 1 end
      if j then add(toks[k]) end
    end
  end
end

-- Finds the places for the probes in one file, and returns its source with the probes. It adds them to `probes`, and the code without a probe to `skipped`.
-- It also adds to `places`, if given, all the code that it finds, with or without a probe: see dev/mutation.lua, which breaks this code.
local function scan(src, toks, library, data, probes, skipped, places)
  places = places or {}
  local m, group = match_braces(toks)
  local inserts, regions, waiting, away = {}, {}, {}, {}

  local function text(first, last)
    return (src:sub(toks[first].s, toks[last].e - 1):gsub("%%[^\n]*", ""):gsub("%s+", " "))
  end

  -- The argument at token k, as the indexes of its first and last token.
  local function arg(k)
    local t = toks[k]
    if not t or t.kind == "eg" then return nil end
    return k, m[k] or k
  end

  -- The region of code with the smallest size around token k, from a list of them.
  local function around(list, k)
    local best
    for _, r in ipairs(list) do
      if r.s < k and k < r.e and (not best or r.s > best.s) then best = r end
    end
    return best
  end

  local function skip(why, k, name)
    skipped[#skipped + 1] = { why = why, library = library, line = toks[k].line, name = name or text(k, k) }
  end

  local function insert(pos, code)
    inserts[#inserts + 1] = { pos = pos, seq = #inserts, text = code }
  end

  -- A new probe for the code at token k. Returns the code of the probe.
  local function probe(kind, k, name, line)
    probes[#probes + 1] = { kind = kind, library = library, at = k, name = name, line = line or toks[k].line }
    return "\\directlua{kDCoverage(" .. #probes .. ")}"
  end

  -- A place holds the source from position `from` up to `to`. `id` is the number of its probe, if it has one.
  local function place(kind, name, line, from, to, id, more)
    local p = { kind = kind, name = name, line = line, from = from, to = to, probe = id }
    for key, value in pairs(more or {}) do p[key] = value end
    places[#places + 1] = p
  end

  -- Definitions: a probe at the start of the code of each macro.
  for k, t in ipairs(toks) do
    local before = t.kind == "cs" and definers[t.text]
    local number = t.kind == "cs" and code_arguments[t.text]
    if before then
      local first, last = k + 1, k + 1
      if toks[first].text == "csname" then
        while toks[last].text ~= "endcsname" do last = last + 1 end
      end
      local name = text(first, last)
      local body = last + 1
      while toks[body] and toks[body].kind ~= "bg" and toks[body].kind ~= "eg" do body = body + 1 end
      if not toks[body] or toks[body].kind == "eg" then
        skip("definitions whose code is not in the same place", k, name)
      else
        regions[#regions + 1] = { s = body, e = m[body], name = name }
        if before ~= "" then waiting[#waiting + 1] = regions[#regions] end
        local probed = #probes
        if first == last and data[toks[first].text] then
          skip("macros that the package reads as data", k, name)
        elseif m[body] == body + 1 then
          skip("macros and keys without code", k, name)
        else
          if around(waiting, k) then before = "\\noexpand" end
          insert(toks[body].e, before .. probe("macro", body, "the macro " .. name, t.line))
        end
        place("macro", "the macro " .. name, t.line, toks[body].e, toks[m[body]].s, #probes > probed and #probes or nil)
      end
    elseif number then
      local first, last = k + 1, k
      for _ = 1, number do
        first, last = arg(last + 1)
        if not first then break end
      end
      if first and toks[first].kind == "bg" then
        local name = text(k, number > 1 and m[k + 1] or k)
        regions[#regions + 1] = { s = first, e = last, name = name }
        insert(toks[first].e, probe("macro", first, name, t.line))
        place("macro", name, t.line, toks[first].e, toks[last].s, #probes)
      else
        skip("constructs that the scanner can't read", k)
      end
    elseif t.kind == "cs" and unread_definers[t.text] then
      skip("constructs that the scanner can't read", k)
    elseif t.kind == "cs" and t.text == "pgfdeclareshape" and m[k + 1] then
      local first, last = arg(m[k + 1] + 1)
      regions[#regions + 1] = { s = first, e = last, name = "the shape " .. text(k + 2, m[k + 1] - 1) }
    end
  end

  -- The full name of the key whose handler starts at token k and ends at position e of the source.
  local function key_name(k, e)
    local first = k
    while first - 1 > group[k] and toks[first - 1].text ~= "," and toks[first - 1].text ~= "[" do first = m[first - 1] or first - 1 end
    local name = src:sub(toks[first].s, e):gsub("%s+", " ")
    if name:sub(1, 1) == "/" then return name end
    -- The path comes from the last `.cd` in the same group, or else from the command that reads the keys.
    for j = k - 1, group[k] + 1, -1 do
      if group[j] == group[k] and toks[j].text == "." and src:match("^%.cd%A", toks[j].s) then
        return key_name(j, toks[j].s - 1) .. name
      end
    end
    local g = group[k]
    if g > 1 and toks[g - 1].text == "tikzset" then return "/tikz/" .. name end
    if g > 1 and toks[g - 1].kind == "eg" and toks[m[g - 1] - 1].text == "pgfqkeys" then
      return text(m[g - 1] + 1, g - 2) .. "/" .. name
    end
    return name
  end

  -- Keys: a probe at the start of the code or of the style.
  for k, t in ipairs(toks) do
    local handler, e = src:match("^%.(%a[%w ]-)()%s*=", t.s)
    local previous = toks[k - 1]
    if t.text == "." and handler and (previous.text == "/" or previous.text == "," or previous.kind == "bg") then
      local base, arguments = handler, nil
      for _, suffix in ipairs({ " args", " n args", " 2 args" }) do
        if handler:sub(-#suffix) == suffix then base, arguments = handler:sub(1, -#suffix - 1), suffix end
      end
      local name = "the key " .. key_name(k, e - 1)
      if code_handlers[base] or style_handlers[base] then
        local first, last = k, nil
        while toks[first].text ~= "=" do first = first + 1 end
        first, last = arg(first + 1)
        if arguments == " args" or arguments == " n args" then first, last = arg(last + 1) end
        -- NOTE: `.add code` and `.add style` have two values, for what goes before and after the rest of the key.
        for part = 1, base:match("^add") and 2 or 1 do
          if part == 2 then first, last = arg(last + 1) end
          if not first then
            skip("constructs that the scanner can't read", k, name)
            break
          end
          -- NOTE: a value can have no braces. It then ends at a comma, or with the group.
          local braces = toks[first].kind == "bg"
          if not braces then
            last = first
            while toks[last + 1] and toks[last + 1].text ~= "," and toks[last + 1].kind ~= "eg" do last = m[last + 1] or last + 1 end
          end
          regions[#regions + 1] = { s = braces and first or first - 1, e = braces and last or last + 1, name = name }
          local probed = #probes
          if braces and last == first + 1 then
            skip("macros and keys without code", k, name)
          else
            local code = (around(waiting, k) and "\\noexpand" or "") .. probe("key", k, part == 2 and name .. ", second part" or name)
            if style_handlers[base] then code = "/utils/exec={" .. code .. "}," end
            insert(braces and toks[first].e or toks[first].s, braces and code or "{" .. code)
            if not braces then insert(toks[last].e, "}") end
          end
          place("key", part == 2 and name .. ", second part" or name, t.line, braces and toks[first].e or toks[first].s, braces and toks[last].s or toks[last].e, #probes > probed and #probes or nil, { style = style_handlers[base] and braces and first or nil })
        end
      elseif base:match("code$") or base:match("style$") then
        skip("constructs that the scanner can't read", k, name)
      end
    end
  end

  -- The last token of the condition of the \if… at token k. The second result is true if TeX could read past it, so the condition needs a \relax.
  local function condition(k)
    local name = toks[k].text
    local function operand(j)
      if toks[j].text == "csname" then
        while toks[j].text ~= "endcsname" do j = j + 1 end
      end
      return j
    end
    if name == "ifdefined" then
      return operand(k + 1)
    elseif name == "ifx" or name == "if" or name == "ifcat" then
      return operand(operand(k + 1) + 1)
    elseif name == "ifdim" then
      local j = k + 1
      while not toks[j].text:match("^[<=>]$") do j = j + 1 end
      -- The second dimension: a number or a macro, then maybe a unit.
      j = j + 1
      if toks[j].kind == "cs" then j = j + 1 end
      while toks[j].text:match("^[%d.+-]$") do j = j + 1 end
      if units[toks[j].text .. toks[j + 1].text] then j = j + 2 end
      if toks[j].text == "relax" then return j end
      return j - 1, true
    elseif not unread_conditions[name] then
      return k
    end
  end

  -- Branches: a probe at the start of each one.
  for k, t in ipairs(toks) do
    -- NOTE: after \newif, \def or \let, also as in `\let\x=\ifx`, it is a name and not a conditional.
    local function before(n) return toks[k - n] and toks[k - n].text end
    local defined = before(1) == "newif" or before(1) == "def" or before(1) == "let" or before(2) == "let" or (before(1) == "=" and before(3) == "let")
    if t.kind == "cs" and not defined and group_conditionals[t.text] then
      local _, last = arg(k + 1)
      local name = text(k, last)
      local groups = {}
      for _, b in ipairs({ "T", "F" }) do
        local first
        first, last = arg(last + 1)
        if not first or toks[first].kind ~= "bg" then
          skip("constructs that the scanner can't read", k, name)
          break
        elseif last == first + 1 then
          skip("branches without code", k, b .. " of " .. name)
          groups[b] = { toks[first].e, toks[last].s }
        else
          insert(toks[first].e, probe("branch", first, b .. " branch of " .. name))
          groups[b] = { toks[first].e, toks[last].s }
          place("branch", b .. " branch of " .. name, toks[first].line, toks[first].e, toks[last].s, #probes)
        end
      end
      if groups.F then place("groups", name, t.line, toks[k].s, toks[last].e, nil, { T = groups.T, F = groups.F }) end
    elseif t.kind == "cs" and not defined and is_if(t.text) then
      -- NOTE: a group can end before the \fi, as in the two parts of `.add code`. Then the branch goes on after the group, so it does have code.
      local stop = m[group[k]] or #toks + 1
      local otherwise, fi, depth = nil, nil, 0
      local j = k + 1
      while j < stop and not fi do
        local u = toks[j]
        if u.kind == "cs" and is_if(u.text) and toks[j - 1].text ~= "newif" then
          depth = depth + 1
        elseif u.kind == "cs" and u.text == "else" and depth == 0 then
          otherwise = j
        elseif u.kind == "cs" and u.text == "fi" then
          if depth == 0 then fi = j end
          depth = depth - 1
        end
        j = m[j] and m[j] > j and m[j] + 1 or j + 1
      end
      local last, open = condition(k)
      local name = last and text(k, last) or text(k, k)
      local first_end = otherwise or fi or stop
      local never = elsewhere[name]
      if last then place("condition", name, t.line, toks[k].s, toks[last].e) end
      if not last then
        skip("constructs that the scanner can't read", k, name)
      elseif last + 1 >= first_end then
        -- NOTE: a probe here would do harm too: in `\ifx\relax#1\else`, with nothing in #1, \ifx would compare the probe instead of \else.
        skip("branches without code", k, "T of " .. name)
      elseif t.text == "if" or t.text == "ifcat" then
        -- NOTE: these expand what follows, so the condition can end anywhere.
        skip("constructs that the scanner can't read", k, name)
      else
        if never == "T" then away[#away + 1] = { s = last, e = first_end } end
        insert(toks[last + 1].s, (open and "\\relax" or "") .. probe("branch", last + 1, "T branch of " .. name))
        place("branch", "T branch of " .. name, toks[last + 1].line, toks[last + 1].s, toks[first_end].s, #probes)
      end
      if otherwise and (otherwise + 1 < (fi or stop) or not fi) then
        if never == "F" then away[#away + 1] = { s = otherwise, e = fi or stop } end
        insert(toks[otherwise + 1].s, probe("branch", otherwise + 1, "F branch of " .. name))
        place("branch", "F branch of " .. name, toks[otherwise + 1].line, toks[otherwise + 1].s, toks[fi or stop].s, #probes)
      else
        skip("branches without code", k, "F of " .. name)
      end
    end
  end

  for _, p in ipairs(probes) do
    if p.library == library then
      -- NOTE: a probe is at the first brace or token of its own code, so this gives the code around it.
      local region = around(regions, p.at)
      p.where = region and region.name or ""
      p.away = around(away, p.at) ~= nil
    end
  end

  -- Insert the probes, and load their code first.
  table.sort(inserts, function(a, b) return a.pos < b.pos or (a.pos == b.pos and a.seq < b.seq) end)
  local out, last = { load_probes }, 1
  for _, ins in ipairs(inserts) do
    out[#out + 1] = src:sub(last, ins.pos - 1)
    out[#out + 1] = ins.text
    last = ins.pos
  end
  out[#out + 1] = src:sub(last)
  return table.concat(out)
end

-- The name of a library, from the name of its file.
local function library_name(file)
  return file:match("^tikzlibrarycommutative%-diagrams%.(.+)%.code%.tex$") or file
end

-- Puts the probes in a copy of the package, in `dir`. It adds to `found`, if given, what it knows of each file: its source, its tokens, their braces, and its places.
function coverage.instrument(source_dir, dir, found)
  local files, sources, tokens, data = {}, {}, {}, {}
  for file in lfs.dir(source_dir) do
    if file:match("%.tex$") or file:match("%.sty$") then files[#files + 1] = file end
  end
  table.sort(files, function(a, b) return library_name(a) < library_name(b) end)
  for _, file in ipairs(files) do
    sources[file] = read(source_dir .. "/" .. file)
    tokens[file] = tokenize(sources[file])
    find_data(sources[file], tokens[file], data)
  end

  local probes, skipped = {}, {}
  for _, file in ipairs(files) do
    local before = #probes
    local places = {}
    local instrumented = scan(sources[file], tokens[file], library_name(file), data, probes, skipped, places)
    if found then
      found[#found + 1] = { file = file, library = library_name(file), src = sources[file], toks = tokens[file], braces = match_braces(tokens[file]), places = places }
    end
    if #probes > before then
      write(dir .. "/" .. file, instrumented)
    else
      skipped[#skipped + 1] = { why = "files that only load others", library = file, line = 1, name = "" }
    end
  end
  write(dir .. "/" .. probe_file, probe_code)

  local rows = {}
  for id, p in ipairs(probes) do
    rows[id] = table.concat({ id, p.kind, p.library, p.line, p.away and "elsewhere" or "here", p.name, p.where }, "\t")
  end
  write(dir .. "/" .. probes_file, table.concat(rows, "\n") .. "\n")
  rows = {}
  for i, s in ipairs(skipped) do
    rows[i] = table.concat({ s.why, s.library, s.line, s.name }, "\t")
  end
  write(dir .. "/" .. skipped_file, table.concat(rows, "\n") .. "\n")
  return 0
end

-- Takes the probes out of a log.
function coverage.clean(log)
  write(log, (read(log):gsub("\\directlua {kDCoverage%(%d+%)}", "")))
end

function coverage.report(dir)
  local f = io.open(dir .. "/" .. probes_file, "rb")
  if not f then return end
  local probes = {}
  for l in f:lines() do
    local id, kind, library, line, place, name, where = l:match("^(%d+)\t([^\t]*)\t([^\t]*)\t(%d+)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
    probes[tonumber(id)] = { id = tonumber(id), kind = kind, library = library, line = tonumber(line), away = place == "elsewhere", name = name, where = where }
  end
  f:close()
  local hit, tests = {}, {}
  local h = io.open(dir .. "/" .. hits_file, "rb")
  if h then
    for l in h:lines() do
      local job, id = l:match("^(%S+) (%d+)$")
      if job then
        hit[tonumber(id)], tests[job] = true, true
      end
    end
    h:close()
  end
  local ntests = 0
  for _ in pairs(tests) do ntests = ntests + 1 end

  local lines = { "Coverage of the package by " .. ntests .. (ntests == 1 and " test file" or " test files") .. ", on LuaTeX:" }
  -- NOTE: if code for other engines ran after all, count it, since the list `elsewhere` is then wrong.
  local function counts(p) return hit[p.id] or not p.away end
  local function total(name, matches)
    local n, nh = 0, 0
    for _, p in ipairs(probes) do
      if counts(p) and matches(p) then
        n = n + 1
        if hit[p.id] then nh = nh + 1 end
      end
    end
    lines[#lines + 1] = string.format("  %-10s %4d / %4d  %5.1f%%", name, nh, n, n > 0 and 100 * nh / n or 100)
  end
  for _, kind in ipairs({ { "macros", "macro" }, { "branches", "branch" }, { "keys", "key" } }) do
    total(kind[1], function(p) return p.kind == kind[2] end)
  end
  total("all", function() return true end)

  local libraries = {}
  for _, p in ipairs(probes) do
    if libraries[#libraries] ~= p.library then libraries[#libraries + 1] = p.library end
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "By library (koinos is src/tikzlibrarycommutative-diagrams.koinos.code.tex, and so on):"
  for _, library in ipairs(libraries) do
    total(library, function(p) return p.library == library end)
  end

  local function list(title, matches)
    local found = {}
    for _, p in ipairs(probes) do
      if not hit[p.id] and matches(p) then found[#found + 1] = p end
    end
    if #found == 0 then return end
    local order = {}
    for i, library in ipairs(libraries) do order[library] = i end
    table.sort(found, function(a, b)
      if a.library ~= b.library then return order[a.library] < order[b.library] end
      return a.line < b.line or (a.line == b.line and a.id < b.id)
    end)
    lines[#lines + 1] = ""
    lines[#lines + 1] = title
    for _, p in ipairs(found) do
      local what = p.name
      if p.where ~= "" then
        what = what .. ", in " .. p.where
      elseif p.kind == "branch" then
        what = what .. ", outside macros and keys"
      end
      lines[#lines + 1] = string.format("  %-14s  %s", p.library .. ":" .. p.line, what)
    end
  end
  list("No test runs this code (library:line, what, where):", function(p) return not p.away end)
  list("This code is for ConTeXt or for other engines, so no test can run it here:", function(p) return p.away end)

  -- What has no probe, so that new code without probes doesn't hide in the totals.
  local skipped, order = {}, {}
  local sf = io.open(dir .. "/" .. skipped_file, "rb")
  if sf then
    for l in sf:lines() do
      local why, library, line, name = l:match("^([^\t]*)\t([^\t]*)\t(%d+)\t(.*)$")
      if why then
        if not skipped[why] then
          skipped[why] = {}
          order[#order + 1] = why
        end
        local rows = skipped[why]
        if name == "" then line = "" end
        if rows[#rows] and rows[#rows].library == library then
          rows[#rows].text = rows[#rows].text .. ", " .. line .. " " .. name
        else
          rows[#rows + 1] = { library = library, text = line .. " " .. name }
        end
      end
    end
    sf:close()
  end
  if #order > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "No probe in these (library, line, what):"
    for _, why in ipairs(order) do
      lines[#lines + 1] = "  " .. why .. ":"
      for _, row in ipairs(skipped[why]) do lines[#lines + 1] = (string.format("    %-10s  %s", row.library, row.text):gsub("%s+$", "")) end
    end
  end
  local text = table.concat(lines, "\n") .. "\n"
  write(dir .. "/" .. report_file, text)
  print("\n" .. text)
  print("This report is also in " .. dir .. "/" .. report_file .. ".")
end

coverage.is_if = is_if

return coverage
