-- Compares what was flown to what the sim file of a game has, and says what to change in it.
-- The estimates are made by the simulation of the addon itself, with the tables of the sim file changed for a moment to see what they would be with other speeds.
-- The parts of the suggestions are in the `suggest` folder: what a taxi map or a network is flown at is here, and its ramps, the speeds by how close the points are, the speeds of the taxi nodes and of the paths, what a path leaves the rest of a flight at, the way taxi nodes are flown past, what is written together or left out (`settle.lua`) and the entries the flights do not need (`prune.lua`) are there.

---What was suggested for the sim file of a game.
---@class SuggestedChanges
---@field simFile string
---@field data TaxiData
---@field lines string[] The lines that say what to add, change or remove, as they were shown.
---@field notes string[] What was said about the paths that are not suggested.

local DISTANCE_SCALE_MIN_FLIGHTS = 3 -- flights on a taxi map without positions (an instance) before its distance is scaled
local DISTANCE_SCALE_MIN_SHARE = 0.02 -- how much longer or shorter than the simulation the flights take, as a share, before it is scaled

---@param ctx AnalysisContext
---@return fun(analyses: FlightAnalysis[], simFile?: string, listJoins?: boolean, prunePaths?: boolean, pruneMap?: number): SuggestedChanges[]
return function(ctx)
	local util = ctx.util
	local format, concat = string.format, table.concat
	local abs = math.abs
	local printf = util.printf

	local folder = ctx.dir .. "/src/analysis/suggest/"
	local common = dofile(folder .. "common.lua")(ctx)
	local ramps = dofile(folder .. "ramps.lua")(ctx, common)
	local spacing = dofile(folder .. "spacing.lua")(ctx, common)
	local suggestNodeSpeeds = dofile(folder .. "nodes.lua")(ctx, common) ---@type fun(m: SuggestMap)
	local suggestShares = dofile(folder .. "shares.lua")(ctx, common) ---@type fun(m: SuggestMap)
	local paths = dofile(folder .. "paths.lua")(ctx, common)
	local joins = dofile(folder .. "joins.lua")(ctx, common)
	local prune = dofile(folder .. "prune.lua")(ctx, common)
	local settle = dofile(folder .. "settle.lua")(ctx, common)
	local findTransit = dofile(ctx.dir .. "/src/analysis/transit.lua")
	local override = common.override

	local NETWORK_MIN_SECONDS = 1 -- seconds the flights of a network are to be closer on average with entries of its own than with those of its taxi map
	local NETWORK_MIN_ROUTES = 2 -- routes of a network that have to be recorded for what they show to be what the rest of the network is flown by

	---@class SuggestGroup
	---@field map number The taxi map.
	---@field network? number The network, where the flights are looked at as those of a network and not of the taxi map.
	---@field flights FlightAnalysis[]
	---@field time table<number, number> The seconds flown at each speed.

	-- The flights by taxi map, and what speeds they were flown at. The flights of a network are apart from those of its taxi map once enough of its routes
	-- are recorded: it is flown by its own rules, so they tell how the routes of it that are not recorded are flown where the taxi map does not.
	---@param analyses FlightAnalysis[]
	---@return SuggestGroup[] groups The taxi maps, then the networks.
	local function groupByMap(analyses)
		local lib = analyses[1].lib
		local routes, count = {}, {} ---@type table<string, boolean>, table<number, number>
		local usable = {} ---@type { a: FlightAnalysis, network?: number }[]
		for _, a in ipairs(analyses) do
			if not a.incomplete and #a.track >= 2 and a.record.area then
				local route = a.record.route
				local network = type(route) == "table" and lib.GetIsolatedNetwork(route[1]) or nil
				usable[#usable + 1] = { a = a, network = network }
				local flown = network and concat(route, ",")
				if network and flown and not routes[flown] then
					routes[flown] = true
					count[network] = (count[network] or 0) + 1
				end
			end
		end
		local byKey, groups = {}, {} ---@type table<string, SuggestGroup>, SuggestGroup[]
		for _, flight in ipairs(usable) do
			local a = flight.a
			-- a network that has a speed is flown by its own entries whatever is recorded of it, so its flights are never those of the taxi map
			local network = flight.network and (count[flight.network] >= NETWORK_MIN_ROUTES or lib.Sim.NETWORK_SPEEDS[flight.network]) and flight.network or nil
			local key = network and ("network " .. network) or tostring(a.record.area)
			local info = byKey[key]
			if not info then
				info = { map = a.record.area, network = network, flights = {}, time = {} }
				byKey[key] = info
				groups[#groups + 1] = info
			end
			info.flights[#info.flights + 1] = a
			for j = 2, #a.track do
				local step = a.steps[j]
				if step.kind == "move" then
					local speed = a:roundSpeed(step.speed)
					info.time[speed] = (info.time[speed] or 0) + step.dt
				end
			end
		end
		table.sort(groups, function(x, y)
			if (x.network == nil) ~= (y.network == nil) then
				return x.network == nil
			end
			return (x.network or x.map) < (y.network or y.map)
		end)
		return groups
	end

	-- the speed most of the time was flown at is the speed of the taxi map
	---@param time table<number, number> The seconds flown at each speed.
	---@param default number
	---@return number
	local function findCruise(time, default)
		local cruise, cruiseTime = default, -1
		for _, speed in ipairs(util.keys(time)) do
			if time[speed] > cruiseTime then
				cruise, cruiseTime = speed, time[speed]
			end
		end
		return cruise
	end

	-- what is looked at for the flights of a taxi map or a network
	---@param lib TaxiTimerLib-1.0
	---@param group SuggestGroup
	---@param transit table<number, number>
	---@param default number
	---@return SuggestMap
	local function newMap(lib, group, transit, default)
		local network = group.network
		local names = network and { speeds = "NETWORK_SPEEDS", ramps = "NETWORK_RAMPS", spacing = "NETWORK_SPACING" } or { speeds = "AREA_SPEEDS", ramps = "AREA_RAMPS", spacing = "AREA_SPACING" }
		---@type SuggestSim
		local sim = { names = names, speeds = lib.Sim[names.speeds], ramps = lib.Sim[names.ramps], spacing = lib.Sim[names.spacing], nodes = lib.Sim.NODE_SPEEDS, paths = lib.Sim.PATH_SPEEDS, pathRamps = lib.Sim.PATH_RAMPS }
		---@type SuggestMap
		return {
			lib = lib, sim = sim, scale = lib.TAXI_SPEED_SCALE, transit = transit, map = group.map, key = network or group.map, network = network ~= nil,
			label = network and format("the network of %s", group.flights[1].data.nodeName(network)) or format("taxi map %d", group.map),
			comment = network and " -- " .. group.flights[1].data.nodeName(network) or "",
			flights = group.flights, cruise = findCruise(group.time, default), tried = {}, out = {}, restores = {}, odd = 0, average = 0, worst = 0,
		}
	end

	-- if the speed of the taxi map is what the flights were flown at
	---@param m SuggestMap
	---@param default number The speed of a taxi map that has no entry.
	local function suggestSpeed(m, default)
		local lib, map, out = m.lib, m.key, m.out
		local name = m.sim.names.speeds
		-- a network goes by the speed of its taxi map until it has one, which it always gets: that is what makes the library fly it by its own entries
		local now = m.sim.speeds[map] or m.network and (lib.Sim.AREA_SPEEDS[m.map] or default) or default
		if m.cruise == now and (m.sim.speeds[map] or not m.network) then
			return
		end
		out[#out + 1] = format("  speed: flown at %d, the sim file uses %d (%s)", m.cruise, now, m.sim.speeds[map] and format("its entry in %s is wrong", name) or format("it has no entry in %s", name))
		if m.cruise == default and not m.network then
			out[#out + 1] = format("    remove from %s:    [%d] = ...", name, map)
			m.restores[#m.restores + 1] = override(lib.Sim, name, map, nil)
		else
			out[#out + 1] = format("    %s %s:    [%d] = %d,%s%s", m.sim.speeds[map] and "change in" or "add to", name, map, m.cruise, m.comment, #m.flights < 2 and (" -- (" .. common.THIN .. ")") or "")
			m.restores[#m.restores + 1] = override(lib.Sim, name, map, m.cruise)
		end
	end

	-- an instance gives no positions to tell how far its flights are, so all there is is how long they took: its distance is scaled for the simulation to take as long
	---@param m SuggestMap
	local function suggestDistanceScale(m)
		local lib, map, out = m.lib, m.map, m.out
		local blind = not m.network and #m.flights >= DISTANCE_SCALE_MIN_FLIGHTS
		for _, a in ipairs(m.flights) do
			blind = blind and a.noPosition
		end
		if not blind then
			return
		end
		local actual, estimated = 0, 0
		for _, a in ipairs(m.flights) do
			local replay = a:replay()
			if replay then
				actual = actual + a.actual - a.jumpTime
				estimated = estimated + replay.duration
			end
		end
		local ratio = estimated > 0 and actual / estimated or 1
		if abs(ratio - 1) >= DISTANCE_SCALE_MIN_SHARE then
			local current = lib.Sim.AREA_DISTANCE_SCALE[map]
			local scaled = util.round((current or 1) * ratio, 3)
			out[#out + 1] = format("  distance: the %d flights took %.1f%% %s than the simulation gives, as there are no positions the distance of the taxi map is scaled", #m.flights, abs(ratio - 1) * 100, ratio > 1 and "longer" or "shorter")
			out[#out + 1] = format("    %s AREA_DISTANCE_SCALE:    [%d] = %s,", current and "change in" or "add to", map, format("%.3f", scaled))
			m.restores[#m.restores + 1] = override(lib.Sim, "AREA_DISTANCE_SCALE", map, scaled)
		end
	end

	-- what to change for one taxi map. The changes stay in the tables of the simulation while the next ones are looked at, as one can make room for another, until `m.restores` puts them back.
	---@param m SuggestMap
	---@param default number
	---@param pathState SuggestPaths
	local function suggestMap(m, default, pathState)
		local name, key = m.sim.names.speeds, m.key
		local new = m.network and m.sim.speeds[key] == nil
		suggestSpeed(m, default)
		suggestDistanceScale(m)
		local tried, takeoffs, landings = ramps.observe(m)
		m.tried = tried
		ramps.suggest(m, takeoffs, landings)
		spacing.suggest(m)
		if new then
			-- a network only gets entries of its own if its flights are closer with them than with those of its taxi map, which it is flown by without a speed
			local own = common.modelError(m.lib, m.map, tried)
			local restore = override(m.lib.Sim, name, key, nil)
			local ofMap = common.modelError(m.lib, m.map, tried)
			restore()
			if own > ofMap - NETWORK_MIN_SECONDS then
				for k = #m.restores, 1, -1 do
					m.restores[k]()
					m.restores[k] = nil
				end
				for k = #m.out, 1, -1 do
					m.out[k] = nil
				end
			end
		end
		suggestNodeSpeeds(m)
		suggestShares(m)
		paths.suggest(m, pathState)
	end

	-- the entries for single paths that the flights do not need, in place of the other suggestions
	---@param analyses FlightAnalysis[]
	---@param simFile string
	---@param pruneMap? number Only the flights of this taxi map are looked at, the entries of the other taxi maps are not.
	---@return string[] suggestions
	local function pruneClient(analyses, simFile, pruneMap)
		local suggestions = {} ---@type string[]
		printf("\nEntries to take out of %s\n", simFile)
		local lib = analyses[1].lib
		local groups = groupByMap(analyses)
		local transit = findTransit(analyses)
		local state = prune.new()
		local default = util.round(lib.TAXI_SPEED_FALLBACK / lib.TAXI_SPEED_SCALE / 5) * 5
		for _, group in ipairs(groups) do
			if not pruneMap or pruneMap == group.map then
				local m = newMap(lib, group, transit, default)
				m.tried = ramps.observe(m)
				prune.map(m, state)
			end
		end
		local unsupported = prune.finish(state, lib)
		if pruneMap then
			unsupported = {} -- the flights of the other taxi maps were not looked at, so what they fly is not known
		end
		if #state.health == 0 then
			print("\n  no flights on that taxi map")
		else
			prune.print(state, suggestions, unsupported)
		end
		return suggestions
	end

	-- Prints what to change in the sim file for the flights of a game to be estimated better.
	---@param analyses FlightAnalysis[] The analyses of the flights, in the order they were recorded.
	---@param simFile string The sim file, for what to say.
	---@param listJoins boolean If every taxi node that was flown past is listed with how it was flown.
	---@return string[] suggestions The lines that say what to add, change or remove, as they were shown.
	---@return string[] notes What was said about the paths that are not suggested.
	local function suggestClient(analyses, simFile, listJoins)
		local suggestions = {} ---@type string[]
		printf("\nSuggested changes to %s\n", simFile)
		local lib = analyses[1].lib
		local default = util.round(lib.TAXI_SPEED_FALLBACK / lib.TAXI_SPEED_SCALE / 5) * 5
		local groups = groupByMap(analyses)
		local transit = findTransit(analyses)
		local changes = 0
		local odd = {} ---@type string[]
		local tried = {} ---@type SuggestMap[]
		local pathState = paths.new()
		pathState.flownAtEnds = function(from, to)
			return joins.flownAtEnds(lib, analyses, from, to)
		end
		for _, group in ipairs(groups) do
			local m = newMap(lib, group, transit, default)
			suggestMap(m, default, pathState)
			tried[#tried + 1] = m
			if #m.out > 0 then
				changes = changes + 1
				printf("\n  %s (%d flights, mostly flown at %d)\n", m.label, #m.flights, m.cruise)
				print("  " .. concat(m.out, "\n  "))
				for _, line in ipairs(m.out) do
					suggestions[#suggestions + 1] = line
				end
			else
				printf("\n  %s (%d flights, mostly flown at %d, off by %.1f sec on average and %.1f at worst): nothing to change\n", m.label, #m.flights, m.cruise, m.average, m.worst)
			end
		end

		if listJoins then
			joins.printRetraceCandidates(lib, analyses)
		end

		-- where the flights went past a taxi node another way than the simulation flies it, with what is suggested for the taxi maps in place: a speed that is right shows the corners it made up for
		local joinLines, candidates = joins.suggest(lib, analyses, listJoins)
		for i = #tried, 1, -1 do
			local m = tried[i]
			for k = #m.restores, 1, -1 do
				m.restores[k]()
			end
		end
		-- with the sim file as it is, to see if the data of a taxi map looks odd
		for _, m in ipairs(tried) do
			for _, seconds in ipairs(common.flightErrors(lib, m.map, m.tried)) do
				m.odd = m.odd + (seconds >= common.ODD_SECONDS and 1 or 0)
			end
			if m.odd > 0 then
				odd[#odd + 1] = format("%s has %d flight%s %d sec or more off", m.label, m.odd, m.odd == 1 and "" or "s", common.ODD_SECONDS)
			end
		end
		if #joinLines > 0 then
			changes = changes + 1
			print("\n  flying past taxi nodes")
			for _, line in ipairs(joinLines) do
				print(line)
				suggestions[#suggestions + 1] = line
			end
		end

		local printed, notes = paths.print(pathState, suggestions)
		if printed then
			changes = changes + 1
		end
		settle(lib, analyses, suggestions, candidates)
		if changes == 0 then
			print("\n  the sim file already matches what was flown")
		end
		print("\n  the speeds are compared rounded to the nearest 5, and the time spent loading another map is left out of how long a flight took")
		if #odd > 0 then
			printf("\n  odd data: %s. Run with --prune (or --prune=MAP for one taxi map) to see which entries for single paths it goes by and which of them are not needed\n", concat(odd, "; "))
		end
		return suggestions, notes
	end

	-- Prints the suggested changes for each of the games the flights are from.
	---@param analyses FlightAnalysis[]
	---@param simFile? string The sim file to compare to instead of the ones of the games.
	---@param listJoins? boolean If every taxi node that was flown past is listed with how it was flown.
	---@return SuggestedChanges[] suggested What was suggested for the sim file of each game.
	return function(analyses, simFile, listJoins, prunePaths, pruneMap)
		local suggested = {} ---@type SuggestedChanges[]
		local clients = {} ---@type table<string, FlightAnalysis[]>
		local order = {} ---@type string[]
		for _, a in ipairs(analyses) do
			local client = a.data.client
			if not clients[client] then
				clients[client] = {}
				order[#order + 1] = client
			end
			clients[client][#clients[client] + 1] = a
		end
		for _, client in ipairs(order) do
			local file = simFile or (ctx.root .. "/libs/TaxiTimerLib/sim_" .. client .. ".lua")
			local lines, notes ---@type string[], string[]?
			if prunePaths then
				lines = pruneClient(clients[client], file, pruneMap)
			else
				lines, notes = suggestClient(clients[client], file, listJoins or false)
			end
			suggested[#suggested + 1] = { simFile = file, data = clients[client][1].data, lines = lines, notes = notes or {} }
		end
		return suggested
	end
end
