-- The taxi map each game map is flown by (`MAP_AREAS`), for the maps flights cross between that have different ones.

---@param ctx AnalysisContext
---@param common table
---@return fun(lib: TaxiTimerLib-1.0, analyses: FlightAnalysis[]): string[], (fun())[]
return function(ctx, common)
	local util = ctx.util
	local format = string.format

	-- Lines for the sim file, and the undo of having them in place for the rest of the suggestions.
	---@param lib TaxiTimerLib-1.0
	---@param analyses FlightAnalysis[]
	---@return string[] lines
	---@return (fun())[] restores
	return function(lib, analyses)
		local areas = {} ---@type table<number, number|false> By the map flights begin on; false where they disagree.
		local crossed = {} ---@type table<number, table<number, number>> Flights from a map over another.
		for _, a in ipairs(analyses) do
			local geometry = a.record.area and not a.incomplete and a:geometry()
			local first = geometry and geometry.points[1]
			if first then
				local home = first.map
				if areas[home] == nil then
					areas[home] = a.record.area
				elseif areas[home] ~= a.record.area then
					areas[home] = false
				end
				for map in pairs(geometry.maps) do
					if map ~= home then
						crossed[home] = crossed[home] or {}
						crossed[home][map] = (crossed[home][map] or 0) + 1
					end
				end
			end
		end

		local wanted, flights = {}, {} ---@type table<number, number>, table<number, number>
		local from = {} ---@type table<number, string> A taxi node flights begin at on the map, to tell which map it is.
		for _, a in ipairs(analyses) do
			local geometry = a.record.route and a:geometry()
			local first = geometry and geometry.points[1]
			if first and not from[first.map] then
				from[first.map] = a.data.nodeName(a.record.route[1])
			end
		end
		for home, others in pairs(crossed) do
			for map, count in pairs(others) do
				-- only where both are known and differ: the same taxi map changes nothing
				if areas[home] and areas[map] and areas[home] ~= areas[map] then
					wanted[home], wanted[map] = areas[home], areas[map]
					flights[home] = (flights[home] or 0) + count
					flights[map] = (flights[map] or 0) + count
				end
			end
		end

		local lines, restores = {}, {} ---@type string[], (fun())[]
		local sim = lib.Sim.MAP_AREAS
		for _, map in ipairs(util.keys(wanted)) do
			if sim[map] ~= wanted[map] then
				lines[#lines + 1] = format("    %s MAP_AREAS:    [%d] = %d, -- where %s is (%d flight%s cross between it and the map of another taxi map)", sim[map] and "change in" or "add to", map, wanted[map], from[map] or "?", flights[map], flights[map] == 1 and "" or "s")
				restores[#restores + 1] = common.override(lib.Sim, "MAP_AREAS", map, wanted[map])
			end
		end
		for _, map in ipairs(util.keys(sim)) do
			if areas[map] == false then
				lines[#lines + 1] = format("    remove from MAP_AREAS:    [%d] = ... -- (the flights that begin on it are of more than one taxi map)", map)
				restores[#restores + 1] = common.override(lib.Sim, "MAP_AREAS", map, nil)
			end
		end
		return lines, restores
	end
end
