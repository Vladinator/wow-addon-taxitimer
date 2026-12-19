-- When the game changes how a route or a taxi map is flown, older flights no longer say how it is flown.
-- The older builds are left out where the newest flights differ.

local SECONDS = 3 -- seconds a route must differ between two builds for the older flights to be left out
local MAP_FLIGHTS = 8 -- newest-build flights a taxi map needs before its speed is compared (a few can all be off-speed paths)
local MAP_SHARE = 0.6 -- share of the time of the newest flights at a speed for it to be the speed of the taxi map

---@param ctx AnalysisContext
---@return fun(list: FlightAnalysis[]): string[]
return function(ctx)
	local util = ctx.util
	local format = string.format

	-- the flights by `group` and the build they were flown on
	---@param list FlightAnalysis[]
	---@param group fun(a: FlightAnalysis): string?
	---@return table<string, table<number, FlightAnalysis[]>> groups
	---@return string[] order
	local function byBuild(list, group)
		local groups, order = {}, {} ---@type table<string, table<number, FlightAnalysis[]>>, string[]
		for _, a in ipairs(list) do
			local build = tonumber(a.record.build)
			local key = not a.incomplete and build and group(a) or nil
			if key and build then
				if not groups[key] then
					groups[key] = {}
					order[#order + 1] = key
				end
				groups[key][build] = groups[key][build] or {}
				table.insert(groups[key][build], a)
			end
		end
		return groups, order
	end

	---@param flights FlightAnalysis[]
	---@param why string
	local function leaveOut(flights, why)
		for _, a in ipairs(flights) do
			a.incomplete = why
		end
	end

	-- the speed a taxi map is mostly flown at, and how much of the time that is
	---@param flights FlightAnalysis[]
	---@return number? speed
	---@return number share
	local function cruise(flights)
		local time = {} ---@type table<number, number>
		local total = 0
		for _, a in ipairs(flights) do
			for j = 2, #a.track do
				local step = a.steps[j]
				if step.kind == "move" then
					local speed = a:roundSpeed(step.speed)
					time[speed] = (time[speed] or 0) + step.dt
					total = total + step.dt
				end
			end
		end
		local best, bestTime ---@type number?, number
		bestTime = 0
		for _, speed in ipairs(util.keys(time)) do
			if time[speed] > bestTime then
				best, bestTime = speed, time[speed]
			end
		end
		return best, total > 0 and bestTime / total or 0
	end

	-- as flown without a speed bonus (Frequent Flier), which is not a change of the route
	---@param flights FlightAnalysis[]
	---@return number seconds
	local function seconds(flights)
		local values = {} ---@type number[]
		for i, a in ipairs(flights) do
			values[i] = (a.actual - a.jumpTime) * (a.record.speedModifier or 1)
		end
		return util.median(values)
	end

	---@param list FlightAnalysis[]
	---@param notes string[]
	local function leaveOutMaps(list, notes)
		local maps, order = byBuild(list, function(a)
			return a.record.area and (a.data.client .. " taxi map " .. tostring(a.record.area)) or nil
		end)
		for _, key in ipairs(order) do
			local builds = util.keys(maps[key])
			local newest = builds[#builds]
			local now, share = nil, 0 ---@type number?, number
			if #maps[key][newest] >= MAP_FLIGHTS then
				now, share = cruise(maps[key][newest])
			end
			if share < MAP_SHARE then
				now = nil
			end
			for i = 1, #builds - 1 do
				local before = cruise(maps[key][builds[i]])
				if now and before and before ~= now then
					local why = format("flown on build %d, the taxi map is flown at another speed since build %d", builds[i], newest)
					leaveOut(maps[key][builds[i]], why)
					notes[#notes + 1] = format("%s was mostly flown at %d on build %d and is flown at %d on build %d: the %d flight%s of build %d are left out", key, before, builds[i], now, newest, #maps[key][builds[i]], #maps[key][builds[i]] == 1 and "" or "s", builds[i])
				end
			end
		end
	end

	-- a route that takes longer or shorter than before
	---@param list FlightAnalysis[]
	---@param notes string[]
	local function leaveOutRoutes(list, notes)
		local routes, order = byBuild(list, function(a)
			local route = {} ---@type string[]
			for i, node in ipairs(a.record.route or {}) do
				route[i] = tostring(node)
			end
			return #route >= 2 and (a.data.client .. " " .. table.concat(route, ">")) or nil
		end)
		for _, key in ipairs(order) do
			local builds = util.keys(routes[key])
			local newest = builds[#builds]
			local now = seconds(routes[key][newest])
			for i = 1, #builds - 1 do
				local flights = routes[key][builds[i]]
				local before = seconds(flights)
				if math.abs(before - now) >= SECONDS then
					leaveOut(flights, format("flown on build %d, the route is flown another way since build %d", builds[i], newest))
					notes[#notes + 1] = format("%s took %.1f sec on build %d and takes %.1f sec on build %d: the %d flight%s of build %d %s left out (flight %d)", flights[1]:routeName(), before, builds[i], now, newest, #flights, #flights == 1 and "" or "s", builds[i], #flights == 1 and "is" or "are", flights[1].index)
				end
			end
		end
	end

	---@param list FlightAnalysis[]
	---@return string[] notes What was left out and why.
	return function(list)
		local notes = {} ---@type string[]
		leaveOutMaps(list, notes)
		leaveOutRoutes(list, notes)
		return notes
	end
end
