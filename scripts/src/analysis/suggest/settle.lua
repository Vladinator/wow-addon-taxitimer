-- Looks at the suggestions that are written as one change: together they are not to leave a flight further off than it is now.
-- A change can show what another one made up for (a path that was flown slower than the simulation has it, on a flight whose corners the simulation flies too long), so the flight is worse with it until the other is in too.
-- A suggestion that goes by one flight is written with the others when a flight needs it for that, and a change no other one makes good is left out and says which flight it is.

local WORSE_SECONDS = 1 -- seconds a flight can get further off, the same as `--check` allows
local HELPS_SECONDS = 0.5 -- seconds the flights that got worse must get closer, in all, for a change to be what they need (less will do where one of them is not worse any more)
local MAX_ROUNDS = 5 -- times the changes are looked at again, as leaving one out can make another flight worse

-- the tables of the sim file with a table in a table for each taxi node
local NESTED = { NODE_JOINS = true, NODE_STOPS = true, NODE_STOP_OFFSETS = true }

---A suggestion as a change to the tables of the simulation.
---@class SettledChange
---@field index number Where its line is in the suggestions.
---@field text string
---@field written boolean If it is one that is written.
---@field thin boolean If it only waits as it goes by one flight.
---@field set fun(): fun() Makes the change, and returns what puts it back.

---@param ctx AnalysisContext
---@param common table
---@return fun(lib: TaxiTimerLib-1.0, analyses: FlightAnalysis[], lines: string[])
return function(ctx, common)
	local util = ctx.util
	local printf = util.printf
	local format = string.format
	local abs = math.abs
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

	-- what makes the change a suggestion says, nothing if the line is not one that sets or removes an entry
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
				-- the entry is for one way of flying past the taxi node, the others it has stay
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
				-- the line after it can say it waits, unless that is a suggestion of its own
				local after = lines[i + 1] or ""
				if reader(lib.Sim, after) then
					after = ""
				end
				changes[#changes + 1] = {
					index = i,
					text = line,
					written = not held.waits(line, after, false),
					thin = held.waits(line, "", false) and not held.waits(line, after, true),
					set = set,
				}
			end
		end
		return changes
	end

	-- the seconds each of the flights is off by with the tables the simulation has now
	---@param lib TaxiTimerLib-1.0
	---@param flights FlightAnalysis[]
	---@return number[]
	local function errorsOf(lib, flights)
		local errors = {} ---@type number[]
		for i, a in ipairs(flights) do
			local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
			for k, id in ipairs(a.record.route) do
				nodes[k] = { nodeID = id }
			end
			local info = lib.GetFlightInfoFromGeometry(lib.GetFlightGeometry(nodes, nil, nil, a.record.trips), a.record.area, a.record.speedModifier)
			errors[i] = info and abs(a.actual - a.jumpTime - info.duration) or 0
		end
		return errors
	end

	-- the same with some of the changes made
	---@param lib TaxiTimerLib-1.0
	---@param flights FlightAnalysis[]
	---@param changes SettledChange[]
	---@param made table<SettledChange, boolean>
	---@return number[]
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

	-- the flights that are further off than they were, the seconds they are that in all, and the one that is the most
	---@param flights FlightAnalysis[]
	---@param before number[]
	---@param now number[]
	---@return FlightAnalysis[] worse
	---@return number[] was What each of them was off by.
	---@return number seconds
	---@return FlightAnalysis? worst
	---@return number count How many flights are worse.
	local function worseThan(flights, before, now)
		local worse, was, seconds = {}, {}, 0 ---@type FlightAnalysis[], number[], number
		local worst, by = nil, 0 ---@type FlightAnalysis?, number
		for i, a in ipairs(flights) do
			local more = now[i] - before[i] - WORSE_SECONDS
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

	-- Settles the suggestions: the lines of the ones that are written with the others or left out say so.
	---@param lib TaxiTimerLib-1.0
	---@param analyses FlightAnalysis[]
	---@param lines string[] The suggestions as they were shown, changed where one is settled another way.
	return function(lib, analyses, lines)
		local changes = readChanges(lib, lines)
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

		for _ = 1, MAX_ROUNDS do
			local worse, was, seconds, worst, count = worseThan(flights, before, errorsWith(lib, flights, changes, made))
			if not worst then
				break
			end
			local errors = errorsWith(lib, worse, changes, made)
			-- if the flights that got worse are closer with the changes that are made now, which is then what they are compared to
			---@return FlightAnalysis? helped The flight that is the most closer, nothing if they are not.
			local function closer()
				local now = errorsWith(lib, worse, changes, made)
				local _, _, remain, _, still = worseThan(worse, was, now)
				if seconds - remain < HELPS_SECONDS and (still >= count or remain >= seconds) then
					return
				end
				local helped, by = worse[1], 0
				for i, a in ipairs(worse) do
					if errors[i] - now[i] > by then
						helped, by = a, errors[i] - now[i]
					end
				end
				seconds, count, errors = remain, still, now
				return helped
			end
			-- what goes by one flight and is what they need is written with the others
			for _, change in ipairs(changes) do
				if seconds > 0 and change.thin and not made[change] then
					made[change] = true
					added[change] = closer()
					made[change] = added[change] ~= nil
				end
			end
			-- and what still makes them worse is left out
			for i = #changes, 1, -1 do
				local change = changes[i]
				if seconds > 0 and change.written and made[change] then
					made[change] = false
					local helped = closer()
					if helped then
						left[change] = format("flight %d (%s) would be further off with it", helped.index, helped:routeName())
					else
						made[change] = true
					end
				end
			end
		end
		-- what was written for a change that is left out after all is not needed
		for change in pairs(added) do
			made[change] = false
			local _, _, seconds = worseThan(flights, before, errorsWith(lib, flights, changes, made))
			if seconds > 0 then
				made[change] = true
			else
				added[change] = nil
			end
		end

		local shown = false
		for _, change in ipairs(changes) do
			local line ---@type string?
			if added[change] then
				line = change.text:gsub(held.ONE_FLIGHT, format("one flight, written as flight %d would be further off without it", added[change].index), 1)
			elseif left[change] then
				line = format("%s (%s: %s)", change.text, held.WORSE, left[change])
			end
			if line then
				if not shown then
					print("\n  changes that go together (no flight is to end up further off than it is)")
					shown = true
				end
				lines[change.index] = line
				printf("    %s: %s\n", added[change] and "written with the others" or "left out", (line:gsub("^%s+", "")))
			end
		end
	end
end
