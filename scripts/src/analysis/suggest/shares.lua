-- The paths that change how fast the rest of the flight is flown, as `PATH_SHARES`: the flights that fly on from one fly what comes after it at a share of the speeds.
-- Paths that are slow look the same from those flights, so it takes a flight that got to the same paths another way at the speeds of the taxi map to tell.

local SHARE_MIN_SECONDS = 5 -- seconds the paths of the flights that fly on from the path must get closer by in all
local SHARE_STEP = 0.05 -- what a share is rounded to

---@param ctx AnalysisContext
---@param common table
---@return fun(m: SuggestMap)
return function(ctx, common)
	local util = ctx.util
	local format = string.format
	local override, secondsOff = common.override, common.secondsOff

	---A flight with the paths it flew in order, and for each the share of the speed of the taxi map each of its stretches was flown at with the yards of it.
	---@class SuggestShareFlight
	---@field flight SuggestFlight
	---@field paths number[]
	---@field flown { share: number, yards: number }[][] By the place of the path among the paths of the flight.

	-- the share most of the yards were flown at, to the nearest step
	---@param yards table<number, number>
	---@return number? share
	local function most(yards)
		local best ---@type number?
		for _, share in ipairs(util.keys(yards)) do
			if not best or yards[share] > yards[best] then
				best = share
			end
		end
		return best
	end

	-- The share the flight flew at after the path at a place among its paths, with the shares the simulation has now taken out of what comes later.
	---@param lib TaxiTimerLib-1.0
	---@param f SuggestShareFlight
	---@param from number The first place that counts.
	---@param to number The last place that counts.
	---@param after number The place of the path the share would be of: the shares of the paths before it are in force, the ones from it on are taken out.
	---@return number? share
	local function shareFlown(lib, f, from, to, after)
		local yards = {} ---@type table<number, number>
		local inForce = 1
		for k = 1, to do
			if k >= from then
				for _, stretch in ipairs(f.flown[k]) do
					local share = util.round(stretch.share / inForce / SHARE_STEP) * SHARE_STEP
					yards[share] = (yards[share] or 0) + stretch.yards
				end
			end
			if k ~= after then
				inForce = inForce * (lib.Sim.PATH_SHARES[f.paths[k]] or 1)
			end
		end
		return most(yards)
	end

	-- the flights with what they flew, the speeds as they were flown (they are read as the ones before the shares the sim file has)
	---@param m SuggestMap
	---@return SuggestShareFlight[]
	local function flightsFlown(m)
		local all = {} ---@type SuggestShareFlight[]
		for _, flight in ipairs(m.tried) do
			local first = (flight.analysis.record.route or {})[1]
			-- a flight on the mount of a taxi node with its own speed says nothing of the speed of the taxi map
			if first and not m.sim.nodes[first] then
				local f = { flight = flight, paths = {}, flown = {} } ---@type SuggestShareFlight
				local read = 1
				for _, stretch in ipairs(flight.intervals) do
					local count = #f.paths
					if f.paths[count] ~= stretch.path then
						read = read * (count > 0 and m.lib.Sim.PATH_SHARES[f.paths[count]] or 1)
						f.paths[count + 1], f.flown[count + 1] = stretch.path, {}
					end
					if stretch.speed then
						table.insert(f.flown[#f.paths], { share = stretch.speed * read / m.cruise, yards = stretch.yards })
					end
				end
				all[#all + 1] = f
			end
		end
		return all
	end

	---A share the flights give for a path.
	---@class SuggestShareFound
	---@field path number
	---@field value? number
	---@field flights SuggestFlight[]
	---@field gain number

	-- The path whose share brings its flights the closest, with the shares the simulation has now.
	---@param m SuggestMap
	---@param all SuggestShareFlight[]
	---@return SuggestShareFound? found
	local function closest(m, all)
		local lib = m.lib
		local says, order = {}, {} ---@type table<number, { share: number, flight: SuggestFlight, later: table<number, boolean> }[]>, number[]
		for _, f in ipairs(all) do
			for k = 1, #f.paths - 1 do
				local share = shareFlown(lib, f, k + 1, #f.paths, k)
				if share then
					local later = {} ---@type table<number, boolean>
					for j = k + 1, #f.paths do
						later[f.paths[j]] = true
					end
					if not says[f.paths[k]] then
						says[f.paths[k]] = {}
						order[#order + 1] = f.paths[k]
					end
					table.insert(says[f.paths[k]], { share = share, flight = f.flight, later = later })
				end
			end
		end
		table.sort(order)
		local found ---@type SuggestShareFound?
		for _, path in ipairs(order) do
			local wanted, agree = says[path][1].share, true
			local flights, later = {}, {} ---@type SuggestFlight[], table<number, boolean>
			for i, say in ipairs(says[path]) do
				agree = agree and say.share == wanted
				flights[i] = say.flight
				for id in pairs(say.later) do
					later[id] = true
				end
			end
			-- a flight that got to one of the paths after it another way, and flew it at the speed of the taxi map
			-- one that flew it at the share too says the path is slow by itself, which is for its own speeds
			local other, slow = false, false
			for _, f in ipairs(all) do
				local came = false
				for k, id in ipairs(f.paths) do
					if later[id] and not came then
						local share = shareFlown(lib, f, k, k, 0)
						other = other or share == 1
						slow = slow or (share == wanted and wanted ~= 1)
					end
					came = came or id == path
				end
			end
			if agree and other and not slow and math.abs(wanted - (lib.Sim.PATH_SHARES[path] or 1)) > SHARE_STEP / 2 then
				local value = math.abs(wanted - 1) > SHARE_STEP / 2 and wanted or nil
				local before = secondsOff(lib, m.map, flights)
				local restore = override(lib.Sim, "PATH_SHARES", path, value)
				local gain = before - secondsOff(lib, m.map, flights)
				restore()
				if gain >= SHARE_MIN_SECONDS and (not found or gain > found.gain) then
					found = { path = path, value = value, flights = flights, gain = gain }
				end
			end
		end
		return found
	end

	---@param m SuggestMap
	return function(m)
		local lib, out = m.lib, m.out
		local all = flightsFlown(m)
		local had = {} ---@type table<number, number>
		for path, share in pairs(lib.Sim.PATH_SHARES) do
			had[path] = share
		end
		-- one at a time, the one that helps the most first: what comes after it is slower for the paths before it too, and is theirs no more once it has its share
		local restores = {} ---@type (fun())[]
		local found = closest(m, all)
		while found do
			local name = found.flights[1].analysis.data.pathName(found.path) or "?"
			local count = #found.flights
			if found.value then
				out[#out + 1] = format("    %s PATH_SHARES:    [%d] = %g, -- %s (%d flight%s flew the rest at that share of the speeds after flying on from it, %.0f sec closer with it)", had[found.path] and "change in" or "add to", found.path, found.value, name, count, count == 1 and "" or "s", found.gain)
			else
				out[#out + 1] = format("    remove from PATH_SHARES:    [%d] = ... -- %s (%d flight%s flew the rest like the taxi map after flying on from it)", found.path, name, count, count == 1 and "" or "s")
			end
			restores[#restores + 1] = override(lib.Sim, "PATH_SHARES", found.path, found.value)
			found = closest(m, all)
		end
		-- the flights were read with the shares the sim file has, so the paths are looked at with those
		for i = #restores, 1, -1 do
			restores[i]()
		end
	end
end
