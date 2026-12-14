-- The taxi nodes whose mount flies at another speed than the others of the taxi map, as `NODE_SPEEDS`. The whole flight is flown on the mount of the node it starts at.
-- Paths that are flown slower look the same from their flights, so it takes a flight that went on past another taxi node at the speed to tell it is the node.

local NODE_MIN_SECONDS = 5 -- seconds the paths of the flights from a taxi node must get closer by in all for it to have a speed

---@param ctx AnalysisContext
---@param common table
---@return fun(m: SuggestMap)
return function(ctx, common)
	local util = ctx.util
	local format = string.format
	local override, secondsOff = common.override, common.secondsOff

	-- the flights by the taxi node they start at
	---@param flights SuggestFlight[]
	---@return table<number, SuggestFlight[]> byNode
	---@return number[] nodeOrder
	local function byStartNode(flights)
		local byNode, nodeOrder = {}, {} ---@type table<number, SuggestFlight[]>, number[]
		for _, flight in ipairs(flights) do
			local first = (flight.analysis.record.route or {})[1]
			if first then
				if not byNode[first] then
					byNode[first] = {}
					nodeOrder[#nodeOrder + 1] = first
				end
				table.insert(byNode[first], flight)
			end
		end
		table.sort(nodeOrder)
		return byNode, nodeOrder
	end

	-- the speed the flights were flown at for most of the time
	---@param flights SuggestFlight[]
	---@param scale number
	---@return number? speed
	local function dominantSpeed(flights, scale)
		local time = {} ---@type table<number, number>
		for _, flight in ipairs(flights) do
			for _, stretch in ipairs(flight.intervals) do
				if stretch.speed and stretch.yards > 0 then
					time[stretch.speed] = (time[stretch.speed] or 0) + stretch.yards / (stretch.speed * scale)
				end
			end
		end
		local dominant, dominantTime = nil, 0
		for _, speed in ipairs(util.keys(time)) do
			if time[speed] > dominantTime then
				dominant, dominantTime = speed, time[speed]
			end
		end
		return dominant
	end

	-- the speed the flights were flown at for most of the time after the first path of their route, which the mount of the node is still flown on
	---@param flights SuggestFlight[]
	---@param scale number
	---@return number? speed Nothing if none of them went on past another taxi node.
	local function onwardSpeed(flights, scale)
		local onward = {} ---@type SuggestFlight[]
		for _, flight in ipairs(flights) do
			local first = flight.intervals[1] and flight.intervals[1].path
			local intervals = {} ---@type FlownStretch[]
			for _, stretch in ipairs(flight.intervals) do
				if stretch.path ~= first then
					intervals[#intervals + 1] = stretch
				end
			end
			if #intervals > 0 then
				onward[#onward + 1] = { intervals = intervals } --[[@as SuggestFlight]]
			end
		end
		return dominantSpeed(onward, scale)
	end

	-- if the flights of every path from the node are closer to how long they took with the speed
	---@param lib TaxiTimerLib-1.0
	---@param map number
	---@param flights SuggestFlight[]
	---@param node number
	---@param speed number
	---@return boolean agree
	local function pathsCloser(lib, map, flights, node, speed)
		local byNext, order = {}, {} ---@type table<number, SuggestFlight[]>, number[]
		for _, flight in ipairs(flights) do
			local to = flight.analysis.record.route[2]
			if not byNext[to] then
				byNext[to] = {}
				order[#order + 1] = to
			end
			table.insert(byNext[to], flight)
		end
		local without = {} ---@type number[]
		for i, to in ipairs(order) do
			without[i] = secondsOff(lib, map, byNext[to])
		end
		local agree = true
		local restore = override(lib.Sim, "NODE_SPEEDS", node, speed)
		for i, to in ipairs(order) do
			agree = agree and secondsOff(lib, map, byNext[to]) < without[i]
		end
		restore()
		return agree
	end

	---@param m SuggestMap
	return function(m)
		local lib, map, out = m.lib, m.map, m.out
		local byNode, nodeOrder = byStartNode(m.tried)
		for _, node in ipairs(nodeOrder) do
			local nodeFlights = byNode[node]
			local dominant = dominantSpeed(nodeFlights, m.scale)
			local had = m.sim.nodes[node]
			local wanted = dominant ~= m.cruise and dominant or nil -- a node that flies like the rest of the taxi map needs none
			local onward = wanted and onwardSpeed(nodeFlights, m.scale) or nil
			-- where a path from it is not closer with the speed, or the flights went on at another, it is paths that are slow, which is for their own speeds to say
			local agree = not wanted or ((onward == nil or onward == wanted) and pathsCloser(lib, map, nodeFlights, node, wanted))
			if dominant and wanted ~= had and agree then
				-- how much closer the flights from the node get to how long they took
				local before = secondsOff(lib, map, nodeFlights)
				local restore = override(lib.Sim, "NODE_SPEEDS", node, wanted)
				local after = secondsOff(lib, map, nodeFlights)
				restore()
				if before - after >= NODE_MIN_SECONDS then
					local name = nodeFlights[1].analysis.data.nodeName(node)
					local count = #nodeFlights
					if wanted then
						out[#out + 1] = format("    %s NODE_SPEEDS:    [%d] = %d, -- %s (%d flight%s from it end up %.0f sec closer with it)", had and "change in" or "add to", node, wanted, name, count, count == 1 and "" or "s", before - after)
						if not onward then
							out[#out + 1] = "    " .. common.NO_ONWARD .. ", fly one that does to see that it is the node and not its paths"
						end
					else
						out[#out + 1] = format("    remove from NODE_SPEEDS:    [%d] = ... -- %s (the %d flight%s from it fly like the rest of the taxi map)", node, name, count, count == 1 and "" or "s")
					end
					-- a speed that is not written is not there when the paths are looked at (otherwise it would hide what they need)
					if onward or not wanted then
						m.restores[#m.restores + 1] = override(lib.Sim, "NODE_SPEEDS", node, wanted)
					end
				end
			end
		end
	end
end
