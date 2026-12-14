-- Finds the single path entries (`PATH_SPEEDS`, `PATH_RAMPS`) the flights no longer need, by taking each out.
-- Path entries are the simulation's last fallback: one made from a first flight can end up doing nothing as the taxi map is fitted better.
-- One is removed at a time, as taking one out changes what another costs.
-- Also says how each taxi map does without any: what an unflown path is estimated with.

local PRUNE_MAX_SECONDS = 0.4 -- seconds the flights on a path may lose in all without its entry: below what an entry is suggested for
local PRUNE_MAX_FLIGHT = 0.4 -- and the most any one flight may lose

---@class SuggestPruneEntry
---@field table "PATH_SPEEDS"|"PATH_RAMPS"
---@field path number
---@field name string
---@field flights number Recorded flights on the path.
---@field cost number Seconds the flights on the path lose in all without it.
---@field worst number And the worst of them.

---How well the flights of a taxi map are estimated.
---@class SuggestPruneHealth
---@field map number
---@field flights number
---@field now SuggestPruneErrors With the sim file as it is.
---@field zone SuggestPruneErrors With none of the single path entries.

---@class SuggestPruneErrors
---@field average number
---@field median number
---@field p90 number The seconds 90% of the flights are within.
---@field over number Flights `ODD_SECONDS` or more off.

---The result over all the taxi maps of a game.
---@class SuggestPrune
---@field removed SuggestPruneEntry[] Not needed.
---@field kept SuggestPruneEntry[] Needed.
---@field health SuggestPruneHealth[]
---@field seen table<string, boolean>
---@field restores (fun())[] Undo of what was taken out.

---@param ctx AnalysisContext
---@param common table
---@return table
return function(ctx, common)
	local util = ctx.util
	local printf = util.printf
	local format = string.format
	local max, min, floor = math.max, math.min, math.floor
	local override, flightErrors = common.override, common.flightErrors

	local prune = {}

	---@return SuggestPrune
	function prune.new()
		return { removed = {}, kept = {}, health = {}, seen = {}, restores = {} }
	end

	-- the flights that fly each path
	---@param flights SuggestFlight[]
	---@return table<number, SuggestFlight[]>
	local function flightsByPath(flights)
		local byPath = {} ---@type table<number, SuggestFlight[]>
		for _, flight in ipairs(flights) do
			local seen = {} ---@type table<number, boolean>
			for _, point in ipairs(flight.geometry.points) do
				local path = point.pathId
				if not seen[path] then
					seen[path] = true
					byPath[path] = byPath[path] or {}
					table.insert(byPath[path], flight)
				end
			end
		end
		return byPath
	end

	---@param errors number[]
	---@return SuggestPruneErrors
	local function summarize(errors)
		local sorted = {} ---@type number[]
		for i, seconds in ipairs(errors) do
			sorted[i] = seconds
		end
		table.sort(sorted)
		local count, sum, over = #sorted, 0, 0
		for _, seconds in ipairs(sorted) do
			sum = sum + seconds
			over = over + (seconds >= common.ODD_SECONDS and 1 or 0)
		end
		if count == 0 then
			return { average = 0, median = 0, p90 = 0, over = 0 }
		end
		return { average = sum / count, median = sorted[floor((count + 1) / 2)], p90 = sorted[min(count, math.ceil(count * 0.9))], over = over }
	end

	-- seconds the flights lose with an entry taken out, in all and at worst
	---@param lib TaxiTimerLib-1.0
	---@param map number
	---@param flights SuggestFlight[]
	---@param name "PATH_SPEEDS"|"PATH_RAMPS"
	---@param path number
	---@return number total
	---@return number worst
	local function costOf(lib, map, flights, name, path)
		local before = flightErrors(lib, map, flights)
		local restore = override(lib.Sim, name, path, nil)
		local after = flightErrors(lib, map, flights)
		restore()
		local total, worst = 0, 0
		for i = 1, #flights do
			local difference = after[i] - before[i]
			total = total + difference
			worst = max(worst, difference)
		end
		return total, worst
	end

	-- What is taken out stays out until `prune.finish`: the next entries are costed without it.
	---@param m SuggestMap
	---@param state SuggestPrune
	function prune.map(m, state)
		local lib = m.lib
		local data = m.flights[1].data
		if #m.tried == 0 then
			return
		end
		local byPath = flightsByPath(m.tried)

		local now = flightErrors(lib, m.map, m.tried)
		local savedSpeeds, savedRamps = lib.Sim.PATH_SPEEDS, lib.Sim.PATH_RAMPS
		lib.Sim.PATH_SPEEDS, lib.Sim.PATH_RAMPS = {}, {}
		local zone = flightErrors(lib, m.map, m.tried)
		lib.Sim.PATH_SPEEDS, lib.Sim.PATH_RAMPS = savedSpeeds, savedRamps
		state.health[#state.health + 1] = { map = m.map, flights = #m.tried, now = summarize(now), zone = summarize(zone) }

		-- cheapest first
		local list = {} ---@type SuggestPruneEntry[]
		for _, name in ipairs({ "PATH_SPEEDS", "PATH_RAMPS" }) do
			for path in pairs(lib.Sim[name]) do
				if byPath[path] and not state.seen[name .. path] then
					local total, worst = costOf(lib, m.map, byPath[path], name, path)
					list[#list + 1] = { table = name, path = path, name = data.pathName(path) or "?", flights = #byPath[path], cost = total, worst = worst }
				end
			end
		end
		table.sort(list, function(a, b)
			if a.cost ~= b.cost then
				return a.cost < b.cost
			end
			return a.path < b.path
		end)
		for _, entry in ipairs(list) do
			state.seen[entry.table .. entry.path] = true
			-- again: what was taken out before can change its cost
			entry.cost, entry.worst = costOf(lib, m.map, byPath[entry.path], entry.table, entry.path)
			if entry.cost <= PRUNE_MAX_SECONDS and entry.worst <= PRUNE_MAX_FLIGHT then
				state.restores[#state.restores + 1] = override(lib.Sim, entry.table, entry.path, nil)
				state.removed[#state.removed + 1] = entry
			else
				state.kept[#state.kept + 1] = entry
			end
		end
	end

	-- Puts back what was taken out.
	---@param state SuggestPrune
	---@param lib TaxiTimerLib-1.0
	---@return number[] unsupported Paths with an entry no flight flies: nothing tells if it is needed.
	function prune.finish(state, lib)
		for i = #state.restores, 1, -1 do
			state.restores[i]()
		end
		state.restores = {}
		local unsupported = {} ---@type number[]
		for _, name in ipairs({ "PATH_SPEEDS", "PATH_RAMPS" }) do
			for path in pairs(lib.Sim[name]) do
				if not state.seen[name .. path] then
					unsupported[#unsupported + 1] = path
				end
			end
		end
		table.sort(unsupported)
		local seen = {} ---@type table<number, boolean>
		local unique = {} ---@type number[]
		for _, path in ipairs(unsupported) do
			if not seen[path] then
				seen[path] = true
				unique[#unique + 1] = path
			end
		end
		return unique
	end

	---@param errors SuggestPruneErrors
	---@return string
	local function describe(errors)
		return format("%5.1f  %5.1f  %3d", errors.average, errors.p90, errors.over)
	end

	-- Prints what was found, and adds the removals to the suggestions.
	---@param state SuggestPrune
	---@param suggestions string[]
	---@param unsupported number[]
	---@return boolean printed
	function prune.print(state, suggestions, unsupported)
		print("\n  how each taxi map is estimated as the sim file is and without its entries for single paths (PATH_SPEEDS and PATH_RAMPS): the seconds the flights are off on average, the seconds 90% of them are within, and how many are 10 sec or more off")
		printf("\n  %-9s %7s   %-19s %-19s\n", "taxi map", "flights", "as the sim file is", "without the entries")
		for _, health in ipairs(state.health) do
			printf("  %-9d %7d   %-19s %-19s%s\n", health.map, health.flights, describe(health.now), describe(health.zone), health.zone.over > health.now.over and "  <- needs them" or "")
		end

		local lines = {} ---@type string[]
		table.sort(state.removed, function(a, b)
			if a.table ~= b.table then
				return a.table < b.table
			end
			return a.path < b.path
		end)
		for _, entry in ipairs(state.removed) do
			lines[#lines + 1] = format("    remove from %s:    [%d] = ... -- %s (%d flight%s, %+.1f sec in all without it%s)", entry.table, entry.path, entry.name, entry.flights, entry.flights == 1 and "" or "s", entry.cost, common.thinNote(entry.flights))
		end
		if #lines > 0 then
			print("\n  entries the flights do not need")
			for _, line in ipairs(lines) do
				print(line)
				suggestions[#suggestions + 1] = line
			end
		else
			printf("\n  every entry that flights fly is needed: %d kept, none can go without a flight being more than %.1f sec worse or the flights on its path more than %.1f sec worse in all\n", #state.kept, PRUNE_MAX_FLIGHT, PRUNE_MAX_SECONDS)
		end

		if #unsupported > 0 then
			local names = {} ---@type string[]
			for i = 1, min(8, #unsupported) do
				names[i] = tostring(unsupported[i])
			end
			printf("\n  %d paths have an entry that no recorded flight flies, so there is nothing to tell if they are needed (%s%s)\n", #unsupported, table.concat(names, ", "), #unsupported > 8 and ", ..." or "")
		end
		print("\n  run the analysis again (with --apply to write the suggestions) after removing entries, as the taxi map is then fitted without them")
		return true
	end

	return prune
end
