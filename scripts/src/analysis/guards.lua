-- Leaves out flights that started away from their route: the recorded route is not the one flown (a bug of the addon), and
-- learning from it would poison the sim file. Where the flight ended is checked by `Flight:checkComplete`.

local START_YARDS = 200 -- how far from the first point of the route the flight can start

---@param ctx AnalysisContext
---@return { check: fun(a: FlightAnalysis): string?, apply: fun(list: FlightAnalysis[]): string[] }
return function(ctx)
	local util = ctx.util
	local format = string.format

	-- how far the flight started from the first point of its route, `nil` if it can not be told
	---@param a FlightAnalysis
	---@return number?
	local function startYards(a)
		local info = a:replay()
		local first = info and info.points[1]
		if not first or a.noPosition then
			return nil
		end
		for _, s in ipairs(a.track) do
			if a:sameMap(s.map, first.map) then
				return util.hypot(s.x - first.x, s.y - first.y)
			end
		end
	end

	-- why the flight must be left out, if it must
	---@param a FlightAnalysis
	---@return string?
	local function check(a)
		local yards = startYards(a)
		if yards and yards > START_YARDS then
			return format("started %.0f yd from the start of its route, so the recorded route is not the one flown", yards)
		end
	end

	---@param list FlightAnalysis[]
	---@return string[] notes The flights that were left out and why.
	local function apply(list)
		local notes = {} ---@type string[]
		for _, a in ipairs(list) do
			local why = not a.incomplete and check(a) or nil
			if why then
				a.incomplete = why
				notes[#notes + 1] = format("flight %d, %s: %s", a.index, a:routeName(), why)
			end
		end
		return notes
	end

	return { check = check, apply = apply }
end
