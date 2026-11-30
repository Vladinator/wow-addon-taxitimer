-- How far apart two flights were at the same seconds of the flight, for `--compare=N,M`, to see where two flights that begin the same way leave each other (a flight that passed a taxi node and one that landed there, or a stop that turned the flight back onto the path it was on).

local STEP = 2 -- seconds between the lines
local LEAVES = { 8, 25 } -- yards apart that are pointed out: where the flights are still on the same track, and where they have left each other

---@return fun(analyses: FlightAnalysis[], first: number, second: number)
return function()
	local format = string.format

	---@param text string
	---@param ... any
	local function say(text, ...)
		print(format(text, ...))
	end

	-- the flight as it was recorded, not the one made of it up to where it landed (that one is listed after it)
	---@param analyses FlightAnalysis[]
	---@param index number
	---@return FlightAnalysis?
	local function find(analyses, index)
		for _, a in ipairs(analyses) do
			if a.index == index then
				return a
			end
		end
	end

	-- where the flight was the seconds after it took off
	---@param a FlightAnalysis
	---@param seconds number
	---@return number? x
	---@return number? y
	---@return number? map
	local function at(a, seconds)
		local want = a.start + seconds
		local track = a.track
		for i = 2, #track do
			if track[i].t >= want then
				local from, to = track[i - 1], track[i]
				local k = (want - from.t) / math.max(to.t - from.t, 1e-6)
				return from.x + (to.x - from.x) * k, from.y + (to.y - from.y) * k, to.map
			end
		end
	end

	---@param analyses FlightAnalysis[]
	---@param first number
	---@param second number
	return function(analyses, first, second)
		local a, b = find(analyses, first), find(analyses, second)
		if not a or not b then
			say("\n--compare needs the numbers of two flights that are in the summary, there is no flight %d", not a and first or second)
			return
		end
		if a.noPosition or b.noPosition then
			say("\nthe game gave no positions for flight %d, so there is nothing to compare", a.noPosition and first or second)
			return
		end
		say("\nflight %d (%s) and flight %d (%s), how far apart they were the same seconds after take off", first, a:routeName(), second, b:routeName())
		say("  %8s  %8s", "seconds", "yards")
		local left = {} ---@type table<number, number>
		local last = math.min(a.end_ - a.start, b.end_ - b.start)
		for seconds = 0, last, STEP do
			local x1, y1, m1 = at(a, seconds)
			local x2, y2, m2 = at(b, seconds)
			if x1 and y1 and x2 and y2 and a:sameMap(m1 or -1, m2 or -1) then
				local yards = math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2)
				say("  %8.1f  %8.0f", seconds, yards)
				for _, limit in ipairs(LEAVES) do
					if yards > limit and not left[limit] then
						left[limit] = seconds
					end
				end
			end
		end
		for _, limit in ipairs(LEAVES) do
			say("  more than %d yd apart from %s", limit, left[limit] and format("%.1f sec", left[limit]) or "never")
		end
	end
end
