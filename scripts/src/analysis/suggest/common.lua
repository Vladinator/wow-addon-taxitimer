-- Shared by the suggestions: changing sim tables for a moment, and how far off the estimates are.

---A flight the speeds of a taxi map are tried on.
---@class SuggestFlight
---@field index number Its number among the recorded ones.
---@field analysis FlightAnalysis
---@field geometry TaxiTimerLib-1.0_FlightGeometry
---@field intervals FlownStretch[]
---@field seconds number Without the time spent loading.

---@alias SuggestTable "AREA_SPEEDS"|"AREA_DISTANCE_SCALE"|"AREA_RAMPS"|"AREA_SPACING"|"NETWORK_SPEEDS"|"NETWORK_RAMPS"|"NETWORK_SPACING"|"NODE_SPEEDS"|"PATH_SHARES"|"NODE_JOINS"|"NODE_STOPS"|"NODE_STOP_OFFSETS"|"RETRACE_EXCEPTIONS"|"PATH_SPEEDS"|"PATH_RAMPS"|"MAP_AREAS"

---The sim tables as they were when the suggestions began.
---@class SuggestSim
---@field names { speeds: SuggestTable, ramps: SuggestTable, spacing: SuggestTable } Of the taxi maps, or of the networks.
---@field speeds table<number, number>
---@field ramps table<number, TaxiTimerLib-1.0_TaxiAreaRamp>
---@field spacing table<number, number[][]>
---@field nodes table<number, number>
---@field paths table<number, table<number, number>>
---@field pathRamps table<number, TaxiTimerLib-1.0_PathRamp>

---One taxi map: each part adds its suggestions to `out` and its undo to `restores`.
---@class SuggestMap
---@field lib TaxiTimerLib-1.0
---@field sim SuggestSim
---@field scale number
---@field transit table<number, number> Taxi nodes flights only pass through.
---@field map number
---@field key number The taxi map, or its isolated network.
---@field network boolean
---@field label string Its name in print.
---@field comment string Ends its entry lines: the network name, or nothing.
---@field flights FlightAnalysis[]
---@field cruise number The speed flown most of the time.
---@field tried SuggestFlight[] Filled in when observed.
---@field out string[]
---@field restores (fun())[]
---@field onPath? table<number, SuggestFlight[]> Filled in on demand.
---@field odd number Flights `ODD_SECONDS` or more off, filled in at the end.
---@field average number Seconds off on average.
---@field worst number And at worst.

---@param ctx AnalysisContext
---@return table
return function(ctx)
	local util = ctx.util
	local abs, max = math.abs, math.max
	local held = dofile(ctx.dir .. "/src/analysis/held.lua")

	local common = {}

	common.ODD_SECONDS = 10 -- seconds off at which the data of a taxi map looks odd
	common.THIN = "one flight" -- said by a suggestion that goes by one flight, which is enough
	common.SMALL = held.SMALL
	common.NO_ONWARD = held.NO_ONWARD

	---@param line string?
	---@return boolean
	function common.isWritten(line)
		return line ~= nil and not held.waits(line, "")
	end

	-- for the end of the brackets after a suggestion
	---@param flights number
	---@return string
	function common.thinNote(flights)
		return flights < 2 and (", " .. common.THIN) or ""
	end

	-- returns the undo
	---@param lib TaxiTimerLib-1.0_Sim
	---@param name SuggestTable
	---@param key number
	---@param value any
	---@return fun() restore
	function common.override(lib, name, key, value)
		local tbl = lib[name]
		local old = tbl[key]
		tbl[key] = value
		return function()
			tbl[key] = old
		end
	end

	-- The ramp of a flight where its paths have none: of its network if the library flies by it, else of its taxi map.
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

	-- a network without a speed is still flown by its taxi map
	---@param m SuggestMap
	---@return TaxiTimerLib-1.0_TaxiAreaRamp?
	function common.rampOfMap(m)
		local sim = m.lib.Sim
		if m.network and sim.NETWORK_SPEEDS[m.key] then
			return sim.NETWORK_RAMPS[m.key]
		end
		return sim.AREA_RAMPS[m.map]
	end

	-- Path by path where seen: too long on one path and too short on another is not right.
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

	-- By the whole flight: what the speeds of a taxi map are fitted with.
	---@param lib TaxiTimerLib-1.0
	---@param area number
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

	-- seconds each flight is off by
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

	-- seconds the flights are off by in all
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

	-- the speed flown from each point, given the points that set one
	---@param speeds table<number, number>
	---@param first number
	---@param last number
	---@param initial? number The speed flown before the first point sets one.
	---@return table<number, number> spread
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
