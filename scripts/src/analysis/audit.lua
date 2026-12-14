-- Finds the entries of a sim file the flights do not give (`--audit`): the tables for single taxi nodes and paths are made again from nothing, and what differs is listed.
-- Each one says what the paths of its flights are off by with and without it, so an entry that was written by hand, or that the analysis no longer makes, shows as one to look into.

local HELPS_SECONDS = 0.5 -- seconds the flights of an entry must be closer by, on average, for it to be one they need
local NODE_SECONDS = 1 -- or seconds the taxi node of the entry is closer to when the flights were there, on the bar
local NODE_YARDS = 40 -- or yards it is closer to where they flew
local AT_ONCE = 6 -- fits that are made again on their own at the same time
local NOWHERE = package.config:sub(1, 1) == "\\" and "NUL" or "/dev/null" -- where what they print goes: one that waits to be read holds up the ones that are read before it

-- the tables that are made again, the ones of a taxi map stay as they are
local TABLES = { "RETRACE_EXCEPTIONS", "NODE_JOINS", "NODE_STOPS", "NODE_STOP_OFFSETS", "NODE_SPEEDS", "PATH_SHARES", "PATH_SPEEDS", "PATH_RAMPS" }
-- the ones with an entry for each way of flying past a taxi node, `[node][from][to]` or `[node][from]` for all of them
local NESTED = { NODE_JOINS = true, NODE_STOPS = true, NODE_STOP_OFFSETS = true }
-- the two tables a path has its speeds in
local PARTNER = { PATH_SPEEDS = "PATH_RAMPS", PATH_RAMPS = "PATH_SPEEDS" }

---An entry of a sim file, down to the way of flying past a taxi node for the tables that have one each.
---@class AuditEntry
---@field name string The table.
---@field keys number[]
---@field value any

---An entry that the sim file and the flights have differently, and that flights fly.
---@class AuditDiffering
---@field entry AuditEntry As the sim file has it, or as the flights give it where the sim file has none.
---@field gives? AuditEntry As the flights give it.
---@field flights FlightAnalysis[]
---@field gap? TodoItem What there is to look into, going by the entry alone.
---@field bar boolean If a taxi node is somewhere else on the bar with it.

---@param ctx AnalysisContext
---@return fun(analyses: FlightAnalysis[], opts: AnalysisOptions, scriptPath: string, brief?: boolean): table<string, TodoItem[]>
return function(ctx)
	local shim, util = ctx.shim, ctx.util
	local apply = dofile(ctx.dir .. "/src/analysis/apply.lua")(ctx) ---@type ApplyChanges
	local printf, warn = util.printf, util.warn
	local format, concat, abs = string.format, table.concat, math.abs

	-- a value as it is written in a sim file
	---@param value any
	---@return string
	local function show(value)
		if type(value) ~= "table" then
			return tostring(value)
		end
		local parts = {} ---@type string[]
		local listed = #value
		for i = 1, listed do
			parts[#parts + 1] = show(value[i])
		end
		local keys = {} ---@type any[]
		for key in pairs(value) do
			if not (type(key) == "number" and key >= 1 and key <= listed) then
				keys[#keys + 1] = key
			end
		end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		for _, key in ipairs(keys) do
			parts[#parts + 1] = format(type(key) == "number" and "[%d] = %s" or "%s = %s", key, show(value[key]))
		end
		return #parts > 0 and ("{ " .. concat(parts, ", ") .. " }") or "{}"
	end

	-- the entries of the tables of a simulation, by what they are for
	---@param sim TaxiTimerLib-1.0_Sim
	---@return table<string, AuditEntry>
	local function entriesOf(sim)
		local entries = {} ---@type table<string, AuditEntry>
		---@param name string
		---@param keys number[]
		---@param value any
		local function add(name, keys, value)
			entries[name .. " " .. concat(keys, " ")] = { name = name, keys = keys, value = value }
		end
		for _, name in ipairs(TABLES) do
			local tbl = sim[name] ---@type table<number, any>
			for key, value in pairs(tbl) do
				if NESTED[name] then
					for from, toNodes in pairs(value) do
						if type(toNodes) == "table" and type(next(toNodes)) == "number" and not toNodes[1] then
							for to, inner in pairs(toNodes) do
								add(name, { key, from, to }, inner)
							end
						else
							add(name, { key, from }, toNodes)
						end
					end
				else
					add(name, { key }, value)
				end
			end
		end
		return entries
	end

	-- sets or takes out an entry in the tables of a simulation, and returns what puts it back
	---@param sim TaxiTimerLib-1.0_Sim
	---@param entry AuditEntry
	---@param value any
	---@return fun() restore
	local function set(sim, entry, value)
		local tbl, keys = sim[entry.name], entry.keys
		local made = {} ---@type { [1]: table, [2]: number }[] The tables that were not there.
		for i = 1, #keys - 1 do
			if type(tbl[keys[i]]) ~= "table" then
				tbl[keys[i]] = {}
				made[#made + 1] = { tbl, keys[i] }
			end
			tbl = tbl[keys[i]]
		end
		local last = keys[#keys]
		local old = tbl[last]
		tbl[last] = value
		return function()
			tbl[last] = old
			for i = #made, 1, -1 do
				made[i][1][made[i][2]] = nil
			end
		end
	end

	-- if a flight is one the entry is for
	---@param a FlightAnalysis
	---@param entry AuditEntry
	---@return boolean
	local function flies(a, entry)
		local route, keys = a:flownNodes(), entry.keys
		if entry.name == "NODE_SPEEDS" then
			return route[1] == keys[1]
		end
		for i = 1, #route - 1 do
			if entry.name == "PATH_SPEEDS" or entry.name == "PATH_RAMPS" then
				local paths = a.data.paths[route[i]]
				if paths and paths[route[i + 1]] == keys[1] then
					return true
				end
			elseif i > 1 and route[i] == keys[1] and (not keys[2] or route[i - 1] == keys[2]) and (not keys[3] or route[i + 1] == keys[3]) then
				return true
			end
		end
		return false
	end

	-- the seconds the paths of the flights are off by in all with the tables the simulation has now, and what a taxi node they pass is off by on the bar
	---@param lib TaxiTimerLib-1.0
	---@param flights FlightAnalysis[]
	---@param node? number
	---@return number seconds
	---@return number[] each
	---@return number nodeSeconds
	---@return number nodeYards
	---@return number whole What the flights are off by as a whole, in all.
	---@return number[] eachWhole
	local function offBy(lib, flights, node)
		local sum, all, each, eachWhole = 0, 0, {}, {} ---@type number, number, number[], number[]
		local nodeSeconds, nodeYards = 0, 0
		for i, a in ipairs(flights) do
			local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
			for k, id in ipairs(a.record.route) do
				nodes[k] = { nodeID = id }
			end
			local info = lib.GetFlightInfoFromGeometry(lib.GetFlightGeometry(nodes, nil, nil, a.record.trips), a.record.area, a.record.speedModifier)
			-- path by path and as a whole: a flight that is off on one path says nothing of an entry for another, and where a path ends is not seen as well as how long the flight took
			local whole = info and abs(a.actual - a.jumpTime - info.duration) or 0
			each[i], eachWhole[i] = a:pathsOff() or whole, whole
			sum, all = sum + each[i], all + whole
			for _, fit in ipairs(node and info and a:checkpointFits(info) or {}) do
				if fit.node == node then
					nodeSeconds, nodeYards = nodeSeconds + abs(fit.seconds), nodeYards + fit.yards
				end
			end
		end
		return sum, each, nodeSeconds, nodeYards, all, eachWhole
	end

	-- The paths an entry changes how the simulation flies, as what two entries have in common when they are one fit.
	---@param data TaxiData
	---@param entry AuditEntry
	---@return number[] paths
	local function touches(data, entry)
		local keys = entry.keys
		if entry.name == "PATH_SPEEDS" or entry.name == "PATH_RAMPS" then
			return { keys[1] }
		end
		local paths = {} ---@type number[]
		if entry.name == "NODE_SPEEDS" then
			for _, path in pairs(data.paths[keys[1]] or {}) do
				paths[#paths + 1] = path
			end
			return paths
		end
		-- flown past: the path arriving and the path leaving, all of the ones leaving where the entry is for any of them
		local node, from, to = keys[1], keys[2], keys[3]
		for start, ends in pairs(data.paths) do
			if ends[node] and (not from or from == start) then
				paths[#paths + 1] = ends[node]
			end
		end
		for stop, path in pairs(data.paths[node] or {}) do
			if not to or to == stop then
				paths[#paths + 1] = path
			end
		end
		return paths
	end

	-- what an entry is for, in words
	---@param data TaxiData
	---@param entry AuditEntry
	---@return string
	local function describe(data, entry)
		local keys = entry.keys
		if entry.name == "PATH_SPEEDS" or entry.name == "PATH_RAMPS" then
			return data.pathName(keys[1]) or "?"
		end
		local text = data.nodeName(keys[1])
		if keys[2] then
			text = format("%s, flying from %s to %s", text, data.nodeName(keys[2]), keys[3] and data.nodeName(keys[3]) or "any taxi node")
		end
		return text
	end

	---@param entry AuditEntry
	---@param value any
	---@return string
	local function line(entry, value)
		return format("%s [%s] = %s", entry.name, concat(entry.keys, "]["), show(value))
	end

	-- a copy of a sim file with the tables that are made again emptied
	---@param simFile string
	---@return string? path
	local function emptied(simFile)
		local text = shim.readfile(simFile)
		if not text then
			return nil
		end
		for _, name in ipairs(TABLES) do
			local _, open = text:find("\nsim." .. name .. " = {", 1, true)
			local close = open and text:find("\n}", open, true)
			if open and close then
				text = text:sub(1, open) .. text:sub(close)
			end
		end
		local path = os.tmpname()
		local file = io.open(path, "wb")
		if not file then
			return nil
		end
		file:write(text)
		file:close()
		return path
	end

	-- the entries the analysis suggested and did not write, by what they are for, with the line that says why
	---@param output string What the analysis printed.
	---@return table<string, string>
	local function waiting(output)
		local held = {} ---@type table<string, string>
		-- the last time it looked is what is still waiting
		local last = 1
		for at in output:gmatch("()\nAgain with the changes") do
			last = tonumber(at) or last
		end
		for text in output:sub(last):gmatch("not written, it needs more flights or a look: ([^\n]*)") do
			local name, entry = text:match("^%a+ %a+ ([A-Z_]+):%s+(%[[^\n]-)%s*%-%-")
			if name then
				local keys = {} ---@type string[]
				for key in entry:gmatch("%[(%d+)%]") do
					keys[#keys + 1] = key
					if #keys == (NESTED[name] and 3 or 1) then
						break
					end
				end
				held[name .. " " .. concat(keys, " ")] = text:match("%((.-)%)%s*$") or text
				if NESTED[name] and #keys == 3 then
					held[name .. " " .. keys[1] .. " " .. keys[2]] = held[name .. " " .. concat(keys, " ")]
				end
			end
		end
		return held
	end

	-- Audits the sim file of one game.
	---@param client string
	---@param flights FlightAnalysis[] The flights of the game that compare to their estimate.
	---@param opts AnalysisOptions
	---@param scriptPath string
	---@param brief boolean If only how many entries differ is said, not each of them.
	---@return TodoItem[] gaps The entries of the sim file the flights do not give, and the ones they are closer without.
	local function auditClient(client, flights, opts, scriptPath, brief)
		local gaps = {} ---@type TodoItem[]
		local data = flights[1].data
		local lib, sim = data.lib, data.lib.Sim
		local simFile = ctx.root .. "/libs/TaxiTimerLib/sim_" .. client .. ".lua"
		local copy = emptied(simFile)
		if not copy then
			warn("unable to make a copy of %s", simFile)
			return gaps
		end
		printf("\nAudit of %s: %s made again from the %d flights of the game\n", simFile, concat(TABLES, ", "), #flights)
		local command = format('""%s" "%s" "--archive=%s" "--sim=%s" --only=%s --apply 2>&1"', arg[-1], scriptPath, opts.archivePath, copy, client)
		local pipe = io.popen(command)
		local output = pipe and pipe:read("*a") or ""
		if pipe then
			pipe:close()
		end
		local made = shim.library(ctx.root, client, { sim = copy })
		os.remove(copy)
		if not made then
			warn("the analysis of the copy failed:\n%s", output:sub(-2000))
			return gaps
		end
		local held = waiting(output)
		local has, gives = entriesOf(sim), entriesOf(made.Sim)

		-- the flights with the tables as the flights give them, for what they make of all of it together
		local _, before, _, _, _, wholeBefore = offBy(lib, flights)
		local kept = {} ---@type table<string, table>
		for _, name in ipairs(TABLES) do
			kept[name], sim[name] = sim[name], made.Sim[name]
		end
		local _, after = offBy(lib, flights)
		for _, name in ipairs(TABLES) do
			sim[name] = kept[name]
		end

		local same = 0
		local differing = {} ---@type AuditDiffering[]
		local groups = { needed = {}, waits = {}, mixed = {}, idle = {}, unflown = {}, against = {}, added = {} } ---@type table<string, string[]>
		local keys = {} ---@type string[]
		for key in pairs(has) do
			keys[#keys + 1] = key
		end
		for key in pairs(gives) do
			if not has[key] then
				keys[#keys + 1] = key
			end
		end
		table.sort(keys)
		for _, key in ipairs(keys) do
			local entry, other = has[key], gives[key]
			if entry and other and show(entry.value) == show(other.value) then
				same = same + 1
			else
				local shown = entry or other
				local own = {} ---@type FlightAnalysis[]
				for _, a in ipairs(flights) do
					if flies(a, shown) then
						own[#own + 1] = a
					end
				end
				-- with the entry of the sim file, against with what the flights give for it: in the sim file as it is, as that is where the entry is flown
				local node = shown.name:sub(1, 5) == "NODE_" and shown.name ~= "NODE_SPEEDS" and shown.keys[1] or nil
				local count = math.max(#own, 1)
				local with, _, withSeconds, withYards, withWhole = offBy(lib, own, node)
				local restore = set(sim, shown, other and other.value or nil)
				-- the speeds of a path and its speeds of taking off and landing are one thing in two tables, so both are what the flights give
				local partner = PARTNER[shown.name]
				local both = partner and gives[partner .. " " .. shown.keys[1]]
				local restoreBoth = partner and set(sim, { name = partner, keys = shown.keys }, both and both.value or nil)
				local without, _, withoutSeconds, withoutYards, withoutWhole = offBy(lib, own, node)
				if restoreBoth then
					restoreBoth()
				end
				restore()
				-- how much closer the flights are with the entry of the sim file: in how long they take, and in where the bar has the taxi node
				-- the paths and the whole have to agree for the seconds to say anything
				local byPaths, byWhole = (without - with) / count, (withoutWhole - withWhole) / count
				local closer = (byPaths > 0) == (byWhole > 0) and (abs(byPaths) < abs(byWhole) and byPaths or byWhole) or 0
				local seconds, yards = (withoutSeconds - withSeconds) / count, (withoutYards - withYards) / count
				local helps = closer >= HELPS_SECONDS or seconds >= NODE_SECONDS or yards >= NODE_YARDS
				local hurts = closer <= -HELPS_SECONDS or seconds <= -NODE_SECONDS or yards <= -NODE_YARDS
				local by = format("%d flight%s, %+.1f sec%s", #own, #own == 1 and "" or "s", -closer, node and format(", the taxi node %+.1f sec and %+.0f yd on the bar", -seconds, -yards) or "")
				local text = format("    %s -- %s", line(shown, shown.value), describe(data, shown))
				if entry and other then
					text = format("%s\n      the flights give %s", text, show(other.value))
				end
				local group ---@type string
				local gap ---@type TodoItem?
				if not entry then
					group = "added"
					text = format("%s (%d flight%s)", text, #own, #own == 1 and "" or "s")
				elseif #own == 0 then
					group = "unflown"
				elseif helps and not hurts then
					group = held[key] and "waits" or "needed"
					text = format("%s (%s%s)", text, by, held[key] and (": " .. held[key]) or "")
					if not held[key] then
						gap = { key = line(shown, shown.value), why = format("in the sim file and its flights are closer with it (%s), but the analysis does not make it", by) }
					end
				elseif hurts and not helps then
					group = "against"
					text = format("%s (%s)", text, by)
					gap = { key = line(shown, shown.value), why = format("in the sim file, but its flights are closer without it (%s)", by) }
				elseif helps then
					group = "mixed"
					text = format("%s (%s)", text, by)
				else
					group = "idle"
					text = format("%s (%d flight%s)", text, #own, #own == 1 and "" or "s")
				end
				groups[group][#groups[group] + 1] = text
				if #own > 0 then
					differing[#differing + 1] = { entry = shown, gives = other, flights = own, gap = gap, bar = abs(seconds) >= NODE_SECONDS or abs(yards) >= NODE_YARDS }
				elseif gap then
					gaps[#gaps + 1] = gap
				end
			end
		end

		-- Fit by fit: the entries that differ and change the same paths are one way of flying them, so they are put in as the flights give them together.
		-- Two fits that fly the flights the same are the same thing written differently, and nothing to look into.
		local fits = {} ---@type AuditDiffering[][]
		local fitOf = {} ---@type table<number, AuditDiffering[]> By path.
		for _, d in ipairs(differing) do
			local fit = { d } ---@type AuditDiffering[]
			for _, path in ipairs(touches(data, d.entry)) do
				local joined = fitOf[path]
				if joined and joined ~= fit then
					for _, other in ipairs(fit) do
						joined[#joined + 1] = other
					end
					for known, of in pairs(fitOf) do
						if of == fit then
							fitOf[known] = joined
						end
					end
					fit = joined
				end
				fitOf[path] = fit
			end
		end
		local listed = {} ---@type table<AuditDiffering[], boolean>
		for _, d in ipairs(differing) do
			for _, path in ipairs(touches(data, d.entry)) do
				local fit = fitOf[path]
				if fit and not listed[fit] then
					listed[fit] = true
					fits[#fits + 1] = fit
				end
				break
			end
		end
		local fitLines = { same = {}, alone = {}, file = {}, flights = {}, mixed = {} } ---@type table<string, string[]>
		---A fit with what the flights make of it.
		---@class AuditJudged
		---@field fit AuditDiffering[]
		---@field verdict string
		---@field text string
		---@field bar boolean
		local judged = {} ---@type AuditJudged[]
		for _, fit in ipairs(fits) do
			local own, seen = {}, {} ---@type FlightAnalysis[], table<FlightAnalysis, boolean>
			local bar = false
			for _, d in ipairs(fit) do
				bar = bar or d.bar
				for _, a in ipairs(d.flights) do
					if not seen[a] then
						seen[a] = true
						own[#own + 1] = a
					end
				end
			end
			local with, eachWith, _, _, _, wholeWith = offBy(lib, own)
			local restores = {} ---@type (fun())[]
			for _, d in ipairs(fit) do
				restores[#restores + 1] = set(sim, d.entry, d.gives and d.gives.value or nil)
			end
			local without, eachWithout, _, _, _, wholeWithout = offBy(lib, own)
			for i = #restores, 1, -1 do
				restores[i]()
			end
			-- a flight is closer one way if its paths or the flight as a whole are, and the other is not closer the other way
			local file, flown, unclear = 0, 0, 0
			local whole, wholeWas = 0, 0
			for i = 1, #own do
				local byPaths, byWhole = eachWithout[i] - eachWith[i], wholeWithout[i] - wholeWith[i]
				whole, wholeWas = whole + wholeWith[i], wholeWas + wholeWithout[i]
				local further, closer = math.max(byPaths, byWhole) > opts.tolerance, math.min(byPaths, byWhole) < -opts.tolerance
				if further and closer then
					unclear = unclear + 1
				elseif further then
					file = file + 1
				elseif closer then
					flown = flown + 1
				end
			end
			local verdict = (unclear > 0 or file > 0 and flown > 0) and "mixed" or file > 0 and "file" or flown > 0 and "flights" or "same"
			local names = {} ---@type string[]
			for i, d in ipairs(fit) do
				names[i] = format("%s [%s]", d.entry.name, concat(d.entry.keys, "]["))
			end
			table.sort(names)
			local text = format("    %s -- %s (%d flight%s: their paths are off by %.1f sec with the sim file and %.1f with what the flights give, the flights as a whole by %.1f and %.1f%s)", concat(names, ", "), describe(data, fit[1].entry), #own, #own == 1 and "" or "s", with, without, whole, wholeWas,
				verdict == "mixed" and format("; %d closer with the sim file, %d with what the flights give, %d where the paths say one and the whole flight the other", file, flown, unclear) or "")
			judged[#judged + 1] = { fit = fit, verdict = verdict, text = text, bar = bar }
		end

		-- Everything made again at once can come out another way than one fit made again with the rest in place, which is what a new recording meets.
		-- So each fit that differs is taken out of a copy of the sim file on its own, and is nothing to look into where the flights are as close with what is made of that.
		local runs = {} ---@type table<AuditJudged, { copy: string, pipe: iofile }>
		---@param j AuditJudged
		local function start(j)
			local lines = {} ---@type string[]
			for _, d in ipairs(j.fit) do
				local of = d.entry.keys
				if has[d.entry.name .. " " .. concat(of, " ")] then
					lines[#lines + 1] = #of == 1 and format("    remove from %s:    [%d] = ...", d.entry.name, of[1])
						or #of == 2 and format("    remove from %s:    [%d] = { [%d] = ... }", d.entry.name, of[1], of[2])
						or format("    remove from %s:    [%d] = { [%d] = { [%d] = ... } }", d.entry.name, of[1], of[2], of[3])
				end
			end
			if j.verdict ~= "same" and #lines == 0 then
				-- nothing of it is in the sim file, which is as the analysis leaves it
				j.verdict = "alone"
			end
			local alone = j.verdict ~= "same" and #lines > 0 and os.tmpname() or nil
			local text = alone and shim.readfile(simFile)
			local file = alone and text and io.open(alone, "wb")
			if alone and text and file then
				file:write(text)
				file:close()
				local run = apply(alone, lines, data) == #lines and io.popen(format('""%s" "%s" "--archive=%s" "--sim=%s" --only=%s --apply > %s 2>&1"', arg[-1], scriptPath, opts.archivePath, alone, client, NOWHERE))
				if run then
					runs[j] = { copy = alone, pipe = run }
				else
					os.remove(alone)
				end
			end
		end
		for at, j in ipairs(judged) do
			-- some are started before the first of them is waited for, so they run at the same time
			if not brief and at % AT_ONCE == 1 then
				for k = at, math.min(at + AT_ONCE - 1, #judged) do
					start(judged[k])
				end
			end
			local run = runs[j]
			if run then
				run.pipe:read("*a")
				run.pipe:close()
				local again = shim.library(ctx.root, client, { sim = run.copy })
				os.remove(run.copy)
				if again then
					local keep = {} ---@type table<string, table>
					for _, name in ipairs(TABLES) do
						keep[name], sim[name] = sim[name], again.Sim[name]
					end
					local _, each, _, _, _, whole = offBy(lib, flights)
					for _, name in ipairs(TABLES) do
						sim[name] = keep[name]
					end
					local further = 0
					for i = 1, #flights do
						if math.max(each[i] - before[i], whole[i] - wholeBefore[i]) > opts.tolerance then
							further = further + 1
						end
					end
					if further == 0 then
						j.verdict = "alone"
					else
						j.text = format("%s\n      taken out on its own, %d flight%s further off with what is made of it", j.text, further, further == 1 and " is" or "s are")
					end
				end
			end
			fitLines[j.verdict][#fitLines[j.verdict] + 1] = j.text
			-- only a fit that flies the flights another way, or has a taxi node elsewhere on the bar, is one to look into
			for _, d in ipairs(j.fit) do
				if d.gap and j.verdict ~= "alone" and (j.verdict ~= "same" or j.bar) then
					gaps[#gaps + 1] = d.gap
				end
			end
		end

		---@param group string
		---@param title string
		local function list(group, title)
			if #groups[group] > 0 and not brief then
				printf("\n  %s (%d)\n%s\n", title, #groups[group], concat(groups[group], "\n"))
			end
		end
		printf("  %d entries are what the flights give\n", same)
		if not brief then
			print("  the others say what their flights are off by with the entry of the sim file, compared to what the flights give for it (less is closer)")
		end
		list("needed", "in the sim file, its flights are closer with it, and the analysis does not make it: a gap in the analysis, or it makes up for something else")
		list("waits", "in the sim file, and the analysis suggests it but does not write it")
		list("mixed", "in the sim file, closer in one way and further off in another with it")
		list("against", "in the sim file, and its flights are closer without it")
		list("idle", "in the sim file, and its flights are as close without it")
		list("unflown", "in the sim file, and no flight of the game flies it")
		list("added", "not in the sim file, the analysis writes it from the flights")
		printf("\n  fit by fit, the entries that differ and change the same paths taken together: %d fly the flights the same either way, %d more are made as good when taken out on their own, %d are closer with the sim file, %d with what the flights give, %d are not one or the other\n", #fitLines.same, #fitLines.alone, #fitLines.file, #fitLines.flights, #fitLines.mixed)
		for _, verdict in ipairs({ "file", "flights", "mixed" }) do
			if #fitLines[verdict] > 0 and not brief then
				printf("\n  %s (%d)\n%s\n", verdict == "file" and "closer with the sim file" or verdict == "flights" and "closer with what the flights give" or "not one or the other: closer for some flights and further off for others, or the paths and the whole flight do not agree", #fitLines[verdict], concat(fitLines[verdict], "\n"))
			end
		end

		-- what the flights make of all of it together
		local better, worse = {}, {} ---@type string[], string[]
		for i, a in ipairs(flights) do
			local change = after[i] - before[i]
			if abs(change) > opts.tolerance then
				local to = change > 0 and worse or better
				to[#to + 1] = format("    flight %d, %s: its paths are off by %.1f sec with the sim file, %.1f with what the flights give", a.index, a:routeName(), before[i], after[i])
			end
		end
		printf("\n  with what the flights give in place of the sim file, %d flights are more than %s sec closer and %d further off\n", #better, tostring(opts.tolerance), #worse)
		if #worse > 0 and not brief then
			print(concat(worse, "\n"))
		end
		return gaps
	end

	return function(analyses, opts, scriptPath, brief)
		local gaps = {} ---@type table<string, TodoItem[]>
		if not opts.archivePath then
			warn("--audit needs the file the flights are kept in")
			return gaps
		end
		local clients, order = {}, {} ---@type table<string, FlightAnalysis[]>, string[]
		for _, a in ipairs(analyses) do
			if not a.incomplete and #a.track >= 2 and a.record.area and a.record.route then
				local client = a.data.client
				if not clients[client] then
					clients[client] = {}
					order[#order + 1] = client
				end
				clients[client][#clients[client] + 1] = a
			end
		end
		for _, client in ipairs(order) do
			if not opts.only or opts.only == client then
				gaps[client] = auditClient(client, clients[client], opts, scriptPath, brief or false)
			end
		end
		return gaps
	end
end
