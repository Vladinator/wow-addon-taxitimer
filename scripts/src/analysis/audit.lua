-- Finds the entries of a sim file the flights do not give (`--audit`): the tables for single taxi nodes and paths are made again from nothing, and what differs is listed.
-- Each one says what its flights are off by with and without it, so an entry that was written by hand, or that the analysis no longer makes, shows as one to look into.

local HELPS_SECONDS = 0.5 -- seconds the flights of an entry must be closer by, on average, for it to be one they need
local NODE_SECONDS = 1 -- or seconds the taxi node of the entry is closer to when the flights were there, on the bar
local NODE_YARDS = 40 -- or yards it is closer to where they flew

-- the tables that are made again, the ones of a taxi map stay as they are
local TABLES = { "RETRACE_EXCEPTIONS", "NODE_JOINS", "NODE_STOPS", "NODE_STOP_OFFSETS", "NODE_SPEEDS", "PATH_SPEEDS", "PATH_RAMPS" }
-- the ones with an entry for each way of flying past a taxi node, `[node][from][to]` or `[node][from]` for all of them
local NESTED = { NODE_JOINS = true, NODE_STOPS = true, NODE_STOP_OFFSETS = true }

---An entry of a sim file, down to the way of flying past a taxi node for the tables that have one each.
---@class AuditEntry
---@field name string The table.
---@field keys number[]
---@field value any

---@param ctx AnalysisContext
---@return fun(analyses: FlightAnalysis[], opts: AnalysisOptions, scriptPath: string)
return function(ctx)
	local shim, util = ctx.shim, ctx.util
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
		local route, keys = a.record.route, entry.keys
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

	-- the seconds the flights are off by in all with the tables the simulation has now, and what a taxi node they pass is off by on the bar
	---@param lib TaxiTimerLib-1.0
	---@param flights FlightAnalysis[]
	---@param node? number
	---@return number seconds
	---@return number[] each
	---@return number nodeSeconds
	---@return number nodeYards
	local function offBy(lib, flights, node)
		local sum, each = 0, {} ---@type number, number[]
		local nodeSeconds, nodeYards = 0, 0
		for i, a in ipairs(flights) do
			local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
			for k, id in ipairs(a.record.route) do
				nodes[k] = { nodeID = id }
			end
			local info = lib.GetFlightInfoFromGeometry(lib.GetFlightGeometry(nodes, nil, nil, a.record.trips), a.record.area, a.record.speedModifier)
			each[i] = info and abs(a.actual - a.jumpTime - info.duration) or 0
			sum = sum + each[i]
			for _, fit in ipairs(node and info and a:checkpointFits(info) or {}) do
				if fit.node == node then
					nodeSeconds, nodeYards = nodeSeconds + abs(fit.seconds), nodeYards + fit.yards
				end
			end
		end
		return sum, each, nodeSeconds, nodeYards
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
	local function auditClient(client, flights, opts, scriptPath)
		local data = flights[1].data
		local lib, sim = data.lib, data.lib.Sim
		local simFile = ctx.root .. "/libs/TaxiTimerLib/sim_" .. client .. ".lua"
		local copy = emptied(simFile)
		if not copy then
			warn("unable to make a copy of %s", simFile)
			return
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
			return
		end
		local held = waiting(output)
		local has, gives = entriesOf(sim), entriesOf(made.Sim)

		-- the flights with the tables as the flights give them, which is what each entry that differs is tried in
		local _, before = offBy(lib, flights)
		local kept = {} ---@type table<string, table>
		for _, name in ipairs(TABLES) do
			kept[name], sim[name] = sim[name], made.Sim[name]
		end
		local _, after = offBy(lib, flights)

		local same = 0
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
				-- with the entry of the sim file, against with what the flights give for it
				local node = shown.name:sub(1, 5) == "NODE_" and shown.name ~= "NODE_SPEEDS" and shown.keys[1] or nil
				local count = math.max(#own, 1)
				local without, _, withoutSeconds, withoutYards = offBy(lib, own, node)
				local restore = set(sim, shown, entry and entry.value or nil)
				local with, _, withSeconds, withYards = offBy(lib, own, node)
				restore()
				-- how much closer the flights are with the entry of the sim file: in how long they take, and in where the bar has the taxi node
				local closer, seconds, yards = (without - with) / count, (withoutSeconds - withSeconds) / count, (withoutYards - withYards) / count
				local helps = closer >= HELPS_SECONDS or seconds >= NODE_SECONDS or yards >= NODE_YARDS
				local hurts = closer <= -HELPS_SECONDS or seconds <= -NODE_SECONDS or yards <= -NODE_YARDS
				local by = format("%d flight%s, %+.1f sec%s", #own, #own == 1 and "" or "s", -closer, node and format(", the taxi node %+.1f sec and %+.0f yd on the bar", -seconds, -yards) or "")
				local text = format("    %s -- %s", line(shown, shown.value), describe(data, shown))
				if entry and other then
					text = format("%s\n      the flights give %s", text, show(other.value))
				end
				local group ---@type string
				if not entry then
					group = "added"
					text = format("%s (%d flight%s)", text, #own, #own == 1 and "" or "s")
				elseif #own == 0 then
					group = "unflown"
				elseif helps and not hurts then
					group = held[key] and "waits" or "needed"
					text = format("%s (%s%s)", text, by, held[key] and (": " .. held[key]) or "")
				elseif hurts and not helps then
					group = "against"
					text = format("%s (%s)", text, by)
				elseif helps then
					group = "mixed"
					text = format("%s (%s)", text, by)
				else
					group = "idle"
					text = format("%s (%d flight%s)", text, #own, #own == 1 and "" or "s")
				end
				groups[group][#groups[group] + 1] = text
			end
		end
		for _, name in ipairs(TABLES) do
			sim[name] = kept[name]
		end

		---@param group string
		---@param title string
		local function list(group, title)
			if #groups[group] > 0 then
				printf("\n  %s (%d)\n%s\n", title, #groups[group], concat(groups[group], "\n"))
			end
		end
		printf("  %d entries are what the flights give\n", same)
		print("  the others say what their flights are off by with the entry of the sim file, compared to what the flights give for it (less is closer)")
		list("needed", "in the sim file, its flights are closer with it, and the analysis does not make it: a gap in the analysis, or it makes up for something else")
		list("waits", "in the sim file, and the analysis suggests it but does not write it")
		list("mixed", "in the sim file, closer in one way and further off in another with it")
		list("against", "in the sim file, and its flights are closer without it")
		list("idle", "in the sim file, and its flights are as close without it")
		list("unflown", "in the sim file, and no flight of the game flies it")
		list("added", "not in the sim file, the analysis writes it from the flights")

		-- what the flights make of all of it together
		local better, worse = {}, {} ---@type string[], string[]
		for i, a in ipairs(flights) do
			local change = after[i] - before[i]
			if abs(change) > opts.tolerance then
				local to = change > 0 and worse or better
				to[#to + 1] = format("    flight %d, %s: off by %.1f sec with the sim file, %.1f with what the flights give", a.index, a:routeName(), before[i], after[i])
			end
		end
		printf("\n  with what the flights give in place of the sim file, %d flights are more than %s sec closer and %d further off\n", #better, tostring(opts.tolerance), #worse)
		if #worse > 0 then
			print(concat(worse, "\n"))
		end
	end

	return function(analyses, opts, scriptPath)
		if not opts.archivePath then
			warn("--audit needs the file the flights are kept in")
			return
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
				auditClient(client, clients[client], opts, scriptPath)
			end
		end
	end
end
