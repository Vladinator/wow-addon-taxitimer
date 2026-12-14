-- What the parts of the suggestions have in common: changing the tables of the simulation for a moment, and how far off the estimates are.

---A flight the speeds of a taxi map are tried on.
---@class SuggestFlight
---@field index number The number of the flight among the recorded ones.
---@field analysis FlightAnalysis
---@field geometry TaxiTimerLib-1.0_FlightGeometry
---@field intervals FlownStretch[]
---@field seconds number How long the flight took, without the time spent loading.

---The tables of the simulation that are changed for a moment.
---@alias SuggestTable "AREA_SPEEDS"|"AREA_DISTANCE_SCALE"|"AREA_RAMPS"|"AREA_SPACING"|"NETWORK_SPEEDS"|"NETWORK_RAMPS"|"NETWORK_SPACING"|"NODE_SPEEDS"|"PATH_SHARES"|"NODE_JOINS"|"NODE_STOPS"|"NODE_STOP_OFFSETS"|"RETRACE_EXCEPTIONS"|"PATH_SPEEDS"|"PATH_RAMPS"

---The tables of the simulation as they were when the suggestions began, the changes that are tried are in the entries of these.
---@class SuggestSim
---@field names { speeds: SuggestTable, ramps: SuggestTable, spacing: SuggestTable } What the tables of the taxi maps are called, or those of the networks.
---@field speeds table<number, number>
---@field ramps table<number, TaxiTimerLib-1.0_TaxiAreaRamp>
---@field spacing table<number, number[][]>
---@field nodes table<number, number>
---@field paths table<number, table<number, number>>
---@field pathRamps table<number, TaxiTimerLib-1.0_PathRamp>

---What is looked at for one taxi map. Each part of the suggestions adds what it suggests to `out`, and what puts back what it changed to `restores`.
---@class SuggestMap
---@field lib TaxiTimerLib-1.0
---@field sim SuggestSim
---@field scale number
---@field transit table<number, number> The taxi nodes that flights only pass through, which are not places to fly from or to.
---@field map number The taxi map.
---@field key number What the entries are for: the taxi map, or the isolated network where the flights are those of one (`lib.GetIsolatedNetwork`).
---@field network boolean
---@field label string What it is called in what is printed.
---@field comment string What the lines of its entries end with: the name of a network, nothing for a taxi map.
---@field flights FlightAnalysis[] The flights on it.
---@field cruise number The speed most of the time was flown at.
---@field tried SuggestFlight[] The flights the speeds are tried on, filled in when they are observed.
---@field out string[]
---@field restores (fun())[]
---@field onPath? table<number, SuggestFlight[]> The flights that fly each path, filled in when it is asked for.
---@field odd number How many of the flights are `ODD_SECONDS` or more off with the tables the simulation has (filled in when the suggestions for the taxi map are done).
---@field average number How far off the estimates of the flights are, as the seconds on average.
---@field worst number And at worst.

---@param ctx AnalysisContext
---@return table
return function(ctx)
	local util = ctx.util
	local abs, max = math.abs, math.max
	local held = dofile(ctx.dir .. "/src/analysis/held.lua")

	local common = {}

	common.ODD_SECONDS = 10 -- seconds a flight can be off by before the data of its taxi map looks odd
	common.THIN = "one flight" -- what a suggestion says when one flight is all there is to go by, which is enough
	common.SMALL = held.SMALL
	common.NO_ONWARD = held.NO_ONWARD

	-- if a suggestion is one that is written
	---@param line string?
	---@return boolean
	function common.isWritten(line)
		return line ~= nil and not held.waits(line, "")
	end

	-- how a suggestion says it goes by one flight, to put at the end of what is in brackets after it
	---@param flights number How many flights it goes by.
	---@return string
	function common.thinNote(flights)
		return flights < 2 and (", " .. common.THIN) or ""
	end

	-- sets `sim[name][key]` and returns what puts it back
	---@param lib TaxiTimerLib-1.0_Sim
	---@param name SuggestTable
	---@param key number
	---@param value any
	---@return fun() restore Puts back what it was.
	function common.override(lib, name, key, value)
		local tbl = lib[name]
		local old = tbl[key]
		tbl[key] = value
		return function()
			tbl[key] = old
		end
	end

	-- The speeds after taking off and before landing a flight goes by where its paths have none: those of its network where the library flies it by them, else those of its taxi map.
	---@param a FlightAnalysis
	---@return TaxiTimerLib-1.0_TaxiAreaRamp?
	function common.rampOf(a)
		local sim, route, area = a.lib.Sim, a.record.route, a.record.area
		local network = route and a.lib.GetIsolatedNetwork(route[1])
		if network and sim.NETWORK_SPEEDS[network] then
			return sim.NETWORK_RAMPS[network]
		end
		return area and sim.AREA_RAMPS[area] or nil
	end

	-- The same for the flights that are looked at together: a network without a speed is still flown by its taxi map.
	---@param m SuggestMap
	---@return TaxiTimerLib-1.0_TaxiAreaRamp?
	function common.rampOfMap(m)
		local sim = m.lib.Sim
		if m.network and sim.NETWORK_SPEEDS[m.key] then
			return sim.NETWORK_RAMPS[m.key]
		end
		return sim.AREA_RAMPS[m.map]
	end

	-- The seconds a flight is off by with the tables the simulation has now: path by path where it was seen flying them, as a flight that is too long on one path and too short on another is not right.
	---@param lib TaxiTimerLib-1.0
	---@param area number
	---@param flight SuggestFlight
	---@return number? seconds `nil` if the simulation has nothing for the flight.
	local function offBy(lib, area, flight)
		local info = lib.GetFlightInfoFromGeometry(flight.geometry, area, flight.analysis.record.speedModifier)
		if not info then
			return nil
		end
		return flight.analysis:pathsOff() or abs(flight.seconds - info.duration)
	end

	-- How far off the estimates of the flights are with the tables the simulation has now, as the seconds on average and at worst.
	-- By the whole flight: it is what the speeds of a taxi map are fitted with, over all of its flights and many times.
	---@param lib TaxiTimerLib-1.0
	---@param area number The taxi map.
	---@param flights SuggestFlight[]
	---@return number average
	---@return number worst
	function common.modelError(lib, area, flights)
		local sum, worst, count = 0, 0, 0
		for _, flight in ipairs(flights) do
			local info = lib.GetFlightInfoFromGeometry(flight.geometry, area, flight.analysis.record.speedModifier)
			if info then
				local err = abs(flight.seconds - info.duration)
				sum = sum + err
				worst = max(worst, err)
				count = count + 1
			end
		end
		if count == 0 then
			return 0, 0
		end
		return sum / count, worst
	end

	-- how many seconds the estimate of each of the flights is off by, in the order of the flights, with the tables the simulation has now
	---@param lib TaxiTimerLib-1.0
	---@param area number
	---@param flights SuggestFlight[]
	---@return number[] errors
	function common.flightErrors(lib, area, flights)
		local errors = {} ---@type number[]
		for i, flight in ipairs(flights) do
			errors[i] = offBy(lib, area, flight) or 0
		end
		return errors
	end

	-- how many seconds the estimates of the flights are off by in all, with the tables the simulation has now
	---@param lib TaxiTimerLib-1.0
	---@param area number
	---@param flights SuggestFlight[]
	---@return number
	function common.secondsOff(lib, area, flights)
		local sum = 0
		for _, flight in ipairs(flights) do
			sum = sum + (offBy(lib, area, flight) or 0)
		end
		return sum
	end

	-- the speed flown from each of the points first to last, given the speeds set at some of them
	---@param speeds table<number, number> The speeds by the point they are set at.
	---@param first number
	---@param last number
	---@param initial? number The speed flown before the first point sets one.
	---@return table<number, number> spread The speed flown from each point.
	function common.spreadSpeeds(speeds, first, last, initial)
		local points = util.keys(speeds)
		local speed = initial or 0
		for _, point in ipairs(points) do
			if point <= first then
				speed = speeds[point]
			end
		end
		local spread = {}
		for point = first, last do
			if speeds[point] then
				speed = speeds[point]
			end
			spread[point] = speed
		end
		return spread
	end

	---@param a table<number, number>?
	---@param b table<number, number>?
	---@return boolean
	function common.sameSpread(a, b)
		if not a or not b then
			return false
		end
		for point, speed in pairs(a) do
			if b[point] ~= speed then
				return false
			end
		end
		for point in pairs(b) do
			if a[point] == nil then
				return false
			end
		end
		return true
	end

	return common
end
