-- What the simulation says about a route, for `--route=ID,ID,...`: how long the flight takes and where each taxi node of the route is on the bar, so a route can be looked at without flying it or finding a recording of it.

---@param loadData TaxiDataLoader
---@return fun(analyses: FlightAnalysis[], route: number[], client?: TaxiTimerLib-1.0_GameFlavor)
return function(loadData)
	local format = string.format

	---@param text string
	---@param ... any
	local function say(text, ...)
		print(format(text, ...))
	end

	-- the taxi map the recorded flights that began at the first taxi node of a route were on, which the speeds of the simulation go by
	---@param analyses FlightAnalysis[]
	---@param first number
	---@return number? area
	local function areaOf(analyses, first)
		local counts = {} ---@type table<number, number>
		local best ---@type number?
		for _, a in ipairs(analyses) do
			local route = a.record.route
			local area = a.record.area
			if area and type(route) == "table" and route[1] == first then
				counts[area] = (counts[area] or 0) + 1
				if not best or counts[area] > counts[best] then
					best = area
				end
			end
		end
		return best
	end

	---@param data TaxiData
	---@param route number[]
	---@return boolean
	local function hasRoute(data, route)
		for i, id in ipairs(route) do
			if not data.nodes[id] or (i > 1 and not (data.paths[route[i - 1]] and data.paths[route[i - 1]][id])) then
				return false
			end
		end
		return true
	end

	---@param analyses FlightAnalysis[]
	---@param route number[]
	---@param client? TaxiTimerLib-1.0_GameFlavor The game to look at, all of the games that have the route if not given.
	return function(analyses, route, client)
		if #route < 2 then
			say("\n--route needs the ids of at least two taxi nodes, like --route=2,6,8")
			return
		end
		local found = false
		for _, game in ipairs({ "mainline", "forever", "vanilla", "classic" }) do
			local data = (not client or client == game) and loadData(game) or nil
			if data and hasRoute(data, route) then
				found = true
				local lib = data.lib
				local area = areaOf(analyses, route[1])
				local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
				for i, id in ipairs(route) do
					nodes[i] = { nodeID = id }
				end
				local info = lib.GetFlightInfoFromGeometry(lib.GetFlightGeometry(nodes), area)
				if info then
					say("\n%s: %s > %s", game, data.nodeName(route[1]), data.nodeName(route[#route]))
					say("  the simulation gives %.1f sec for %.0f yd (%.0f yd seen from above), at the speeds of taxi map %s", info.duration, info.distance, info.distance2D, tostring(area or "none (30)"))
					say("  %-6s %-6s %8s %8s %8s %6s  %s", "node", "number", "notch", "lands", "offset", "point", "taxi node")
					for k, checkpoint in ipairs(lib.GetFlightCheckpoints(info)) do
						say("  %-6d %-6d %8.1f %8.1f %8.1f %6d  %s", checkpoint.nodeID, k, checkpoint.time, checkpoint.landTime, checkpoint.offset, checkpoint.pointIndex, data.nodeName(checkpoint.nodeID))
					end
					say("  the notch is where the bar shows the taxi node (and the last time a stop can be asked for), lands is when the flight lands at it after a stop")
				end
			end
		end
		if not found then
			say("\nno game has a route through the taxi nodes %s (they have to be in the order they are flown, with a path from each to the next)", table.concat(route, ", "))
		end
	end
end
