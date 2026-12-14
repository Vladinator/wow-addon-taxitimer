-- Settles the written suggestions as one change: together they may not leave the paths of a flight further off.
-- A change can expose what another made up for: one too small alone is then added, one nothing fixes is left out.

local WORSE_SECONDS = 1 -- seconds the paths or the whole of a flight may get further off, as `--check` allows
local HELPS_SECONDS = 0.5 -- seconds the worse flights must get closer in all for a change to be what they need (less if one stops being worse)
local LEG_SECONDS = 1 -- seconds off for a path to be what the flight is further off for
local MAX_ROUNDS = 5 -- rounds, as leaving a change out can make another flight worse

-- the sim tables nested per taxi node
local NESTED = { NODE_JOINS = true, NODE_STOPS = true, NODE_STOP_OFFSETS = true }

---Seconds a flight is off by.
---@class SettledError
---@field paths number Its paths, in all.
---@field whole number The flight as a whole.

---A suggestion as a change to the tables of the simulation.
---@class SettledChange
---@field index? number Its line in the suggestions, nil if only shown when written.
---@field text string
---@field written boolean
---@field small boolean Waits only for being too little on its own.
---@field set fun(): fun() Makes the change and returns the undo.

---@param ctx AnalysisContext
---@param common table
---@return fun(lib: TaxiTimerLib-1.0, analyses: FlightAnalysis[], lines: string[], candidates: string[])
return function(ctx, common)
	local util = ctx.util
	local printf = util.printf
	local format = string.format
	local abs, max = math.abs, math.max
	local held = dofile(ctx.dir .. "/src/analysis/held.lua")
	local compile = loadstring or load
	local override = common.override

	---@param value any
	---@return any
	local function copy(value)
		if type(value) ~= "table" then
			return value
		end
		local out = {}
		for key, inner in pairs(value) do
			out[key] = copy(inner)
		end
		return out
	end

	-- returns what makes the change of a line, nil if the line sets or removes no entry
	---@param sim TaxiTimerLib-1.0_Sim
	---@param text string
	---@return (fun(): fun())?
	local function reader(sim, text)
		local action, name, rest = text:match("^%s*(%a+) %a+ ([A-Z_]+):%s+(%[.+)$")
		local key = rest and tonumber(rest:match("^%[(%d+)%]"))
		if not key or type(sim[name]) ~= "table" or (action ~= "add" and action ~= "change" and action ~= "remove") then
			return
		end
		local entry = rest:match("^(.-)%s*%-%-") or rest
		if action == "remove" then
			local fromText, toText = entry:match("^%[%d+%] = { %[(%d+)%] = { %[(%d+)%] = ")
			local from, to = tonumber(fromText), tonumber(toText)
			return function()
				local value ---@type any
				if from and to then
					value = copy(sim[name][key]) or {}
					if type(value[from]) == "table" then
						value[from][to] = nil
					end
				end
				return override(sim, name, key, value)
			end
		end
		local chunk = compile("return {" .. entry .. "}")
		local ok, values = pcall(chunk or error)
		if not ok or type(values) ~= "table" or values[key] == nil then
			return
		end
		return function()
			local value = values[key]
			if NESTED[name] then
				-- only this way of flying past the taxi node, its other entries stay
				local merged = copy(sim[name][key]) or {}
				for from, toNodes in pairs(value) do
					if type(toNodes) == "table" then
						if type(merged[from]) ~= "table" then
							merged[from] = {}
						end
						for to, inner in pairs(toNodes) do
							merged[from][to] = inner
						end
					else
						merged[from] = toNodes
					end
				end
				value = merged
			end
			return override(sim, name, key, value)
		end
	end

	---@param lib TaxiTimerLib-1.0
	---@param lines string[]
	---@return SettledChange[]
	local function readChanges(lib, lines)
		local changes = {} ---@type SettledChange[]
		for i, line in ipairs(lines) do
			local set = reader(lib.Sim, line)
			if set then
				-- the next line can say it waits, unless it is a suggestion itself
				local after = lines[i + 1] or ""
				if reader(lib.Sim, after) then
					after = ""
				end
				changes[#changes + 1] = {
					index = i,
					text = line,
					written = not held.waits(line, after),
					small = line:find(held.SMALL, 1, true) ~= nil,
					set = set,
				}
			end
		end
		return changes
	end

	-- what each flight is off by now
	---@param lib TaxiTimerLib-1.0
	---@param flights FlightAnalysis[]
	---@return SettledError[]
	local function errorsOf(lib, flights)
		local errors = {} ---@type SettledError[]
		for i, a in ipairs(flights) do
			local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
			for k, id in ipairs(a.record.route) do
				nodes[k] = { nodeID = id }
			end
			local info = lib.GetFlightInfoFromGeometry(lib.GetFlightGeometry(nodes, nil, nil, a.record.trips), a.record.area, a.record.speedModifier)
			local whole = info and abs(a.actual - a.jumpTime - info.duration) or 0
			errors[i] = { paths = a:pathsOff() or whole, whole = whole }
		end
		return errors
	end

	-- the same with some of the changes made
	---@param lib TaxiTimerLib-1.0
	---@param flights FlightAnalysis[]
	---@param changes SettledChange[]
	---@param made table<SettledChange, boolean>
	---@return SettledError[]
	local function errorsWith(lib, flights, changes, made)
		local restores = {} ---@type (fun())[]
		for _, change in ipairs(changes) do
			if made[change] then
				restores[#restores + 1] = change.set()
			end
		end
		local errors = errorsOf(lib, flights)
		for i = #restores, 1, -1 do
			restores[i]()
		end
		return errors
	end

	-- the written changes the seconds of a flight depend on
	---@param lib TaxiTimerLib-1.0
	---@param flight FlightAnalysis
	---@param changes SettledChange[]
	---@param made table<SettledChange, boolean>
	---@return SettledChange[]
	local function touching(lib, flight, changes, made)
		local group = {} ---@type SettledChange[]
		local now = errorsWith(lib, { flight }, changes, made)[1].paths
		for _, change in ipairs(changes) do
			if made[change] and change.written then
				made[change] = false
				if abs(errorsWith(lib, { flight }, changes, made)[1].paths - now) >= 0.1 then
					group[#group + 1] = change
				end
				made[change] = true
			end
		end
		return group
	end

	-- the flights further off than before, by how much in all, and the worst
	---@param flights FlightAnalysis[]
	---@param before SettledError[]
	---@param now SettledError[]
	---@return FlightAnalysis[] worse
	---@return SettledError[] was What each of them was off by.
	---@return number seconds
	---@return FlightAnalysis? worst
	---@return number count
	local function worseThan(flights, before, now)
		local worse, was, seconds = {}, {}, 0 ---@type FlightAnalysis[], SettledError[], number
		local worst, by = nil, 0 ---@type FlightAnalysis?, number
		for i, a in ipairs(flights) do
			local more = held.furtherOff(now[i].paths - before[i].paths, now[i].whole - before[i].whole) - WORSE_SECONDS
			if more > 0 then
				worse[#worse + 1], was[#was + 1] = a, before[i]
				seconds = seconds + more
				if more > by then
					worst, by = a, more
				end
			end
		end
		return worse, was, seconds, worst, #worse
	end

	-- Per path of the flight a change is left out for: seconds off without and with it.
	-- A change that brings its own path closer is right: the flight is worse for another path it made up for.
	---@param flight FlightAnalysis
	---@param changes SettledChange[]
	---@param made table<SettledChange, boolean>
	---@param change SettledChange
	---@return string? what What it shows, for the line of the change.
	local function whereTo(flight, changes, made, change)
		---@return FlightLeg[]?
		local function legs()
			local restores = {} ---@type (fun())[]
			for _, other in ipairs(changes) do
				if made[other] then
					restores[#restores + 1] = other.set()
				end
			end
			local found = flight:legs()
			for i = #restores, 1, -1 do
				restores[i]()
			end
			return found
		end
		local without = legs()
		made[change] = true
		local with = legs()
		made[change] = false
		if not without or not with or #without ~= #with then
			return
		end
		local own, other, otherBy = 0, nil, LEG_SECONDS ---@type number, number?, number
		for i, leg in ipairs(without) do
			local was, now = leg.seen - leg.sim, with[i].seen - with[i].sim
			if leg.seen == 0 or with[i].seen == 0 then
				was, now = 0, 0 -- too little of it was seen
			end
			printf("      %+5.1f sec without it, %+5.1f with it on %s\n", was, now, flight.data.pathName(leg.path) or ("path " .. leg.path))
			if abs(now - was) >= 0.1 then
				own = own + abs(now) - abs(was)
			elseif abs(now) >= otherBy then
				other, otherBy = leg.path, abs(now)
			end
		end
		if own > 0 then
			return held.OWN
		end
		return other and format(held.OTHER, other) or nil
	end

	-- The lines of the suggestions written with the others or left out say so.
	---@param lib TaxiTimerLib-1.0
	---@param analyses FlightAnalysis[]
	---@param lines string[] Changed where one is settled another way.
	---@param candidates string[] Too little on their own, added where a flight needs it.
	return function(lib, analyses, lines, candidates)
		local changes = readChanges(lib, lines)
		for _, change in ipairs(readChanges(lib, candidates)) do
			change.index = nil
			changes[#changes + 1] = change
		end
		local made = {} ---@type table<SettledChange, boolean>
		local any = false
		for _, change in ipairs(changes) do
			made[change] = change.written
			any = any or change.written
		end
		if not any then
			return
		end
		local flights = {} ---@type FlightAnalysis[]
		for _, a in ipairs(analyses) do
			if not a.incomplete and #a.track >= 2 and a.record.area and a.record.route then
				flights[#flights + 1] = a
			end
		end
		local before = errorsOf(lib, flights)
		local added, left = {}, {} ---@type table<SettledChange, FlightAnalysis>, table<SettledChange, string>
		local leftFor = {} ---@type table<SettledChange, FlightAnalysis> The flight each change is left out for.
		local tried = {} ---@type table<SettledChange, boolean> Added and taken out again: another flight was worse with them.

		for _ = 1, MAX_ROUNDS do
			local worse, was, seconds, worst, count = worseThan(flights, before, errorsWith(lib, flights, changes, made))
			if not worst then
				break
			end
			local errors = errorsWith(lib, worse, changes, made)
			-- if the worse flights are closer with the changes made now, which they are then compared to
			---@return FlightAnalysis? helped The flight most closer, nil if none.
			local function closer()
				local now = errorsWith(lib, worse, changes, made)
				local _, _, remain, _, still = worseThan(worse, was, now)
				if seconds - remain < HELPS_SECONDS and (still >= count or remain >= seconds) then
					return
				end
				local helped, by = worse[1], 0
				for i, a in ipairs(worse) do
					local gain = max(errors[i].paths - now[i].paths, errors[i].whole - now[i].whole)
					if gain > by then
						helped, by = a, gain
					end
				end
				seconds, count, errors = remain, still, now
				return helped
			end
			-- what is too little on its own but needed is written with the others
			for _, change in ipairs(changes) do
				if seconds > 0 and change.small and not made[change] and not tried[change] then
					made[change] = true
					added[change] = closer()
					made[change] = added[change] ~= nil
				end
			end
			-- and what still makes them worse is left out
			for i = #changes, 1, -1 do
				local change = changes[i]
				if seconds > 0 and (change.written or added[change]) and made[change] then
					made[change] = false
					local helped = closer()
					if helped and added[change] then
						added[change], tried[change] = nil, true
					elseif helped then
						leftFor[change] = helped
						left[change] = format("flight %d (%s) would be further off with it", helped.index, helped:routeName())
					else
						made[change] = true
					end
				end
			end
			-- changes that only make a flight worse together are left out together
			if seconds > 0 then
				local group = touching(lib, worst, changes, made)
				for _, change in ipairs(group) do
					made[change] = false
				end
				local helped = #group > 1 and closer() or nil
				for _, change in ipairs(group) do
					if helped then
						leftFor[change] = helped
						left[change] = format("flight %d (%s) would be further off with it and the %d it is left out with", helped.index, helped:routeName(), #group - 1)
					else
						made[change] = true
					end
				end
			end
		end
		-- the speeds and ramp of a path are one change in two lines: neither is written without the other
		local ofPath = {} ---@type table<string, SettledChange[]>
		for _, change in ipairs(changes) do
			local path = change.text:match("PATH_SPEEDS:%s+%[(%d+)%]") or change.text:match("PATH_RAMPS:%s+%[(%d+)%]")
			if path and change.written then
				ofPath[path] = ofPath[path] or {}
				table.insert(ofPath[path], change)
			end
		end
		for _, pair in pairs(ofPath) do
			for i, change in ipairs(pair) do
				local other = pair[3 - i]
				if other and left[change] and made[other] then
					made[other] = false
					leftFor[other], left[other] = leftFor[change], left[change]
				end
			end
		end
		-- nor is what was added for a change that is left out after all
		for change in pairs(added) do
			made[change] = false
			local _, _, seconds = worseThan(flights, before, errorsWith(lib, flights, changes, made))
			if seconds > 0 then
				made[change] = true
			else
				added[change] = nil
			end
		end

		-- the entries of a network do nothing without its speed
		local noSpeed = {} ---@type table<string, boolean> By the network.
		for _, change in ipairs(changes) do
			local network = change.text:match("add to NETWORK_SPEEDS:%s+%[(%d+)%]")
			if network and not made[change] then
				noSpeed[network] = true
			end
		end
		for _, change in ipairs(changes) do
			local name, network = change.text:match("add to (NETWORK_%u+):%s+%[(%d+)%]")
			if name and name ~= "NETWORK_SPEEDS" and noSpeed[network] and made[change] then
				made[change] = false
				left[change] = "the speed of its network is left out, and it does nothing without that"
			end
		end

		local shown = false
		for _, change in ipairs(changes) do
			local line ---@type string?
			if added[change] then
				line = change.text:gsub(held.SMALL, format("written as flight %d would be further off without it", added[change].index), 1)
			elseif left[change] then
				line = format("%s (%s: %s)", change.text, held.WORSE, left[change])
			end
			if line then
				if not shown then
					print("\n  changes that go together (the paths of no flight are to end up further off than they are)")
					shown = true
				end
				printf("    %s: %s\n", added[change] and "written with the others" or "left out", (line:gsub("^%s+", "")))
				local what = leftFor[change] and whereTo(leftFor[change], changes, made, change)
				if what then
					line = line:gsub("%)$", "; " .. what .. ")")
					printf("      %s\n", what)
				end
				lines[change.index or #lines + 1] = line
			end
		end
	end
end
