-- How flights pass a taxi node (`NODE_JOINS`, `RETRACE_EXCEPTIONS`) and where the bar shows it (`NODE_STOPS`).

local DIVERGE_SLACK_SECONDS = 1 -- seconds past the last shared sample the arriving path may end: the routes divide between samples
local JOIN_MIN_SECONDS = 0.5 -- seconds the flights must get closer in all, on their paths; samples are a second apart
local JOIN_TRIM_POINTS = 2 -- points at each end of what was flown that it is also tried without
local JOIN_YARDS = 10 -- yards per flight the simulated distance may get further from the flown one
local CHECKPOINT_MIN_YARDS = 40 -- yards from where the simulation reaches the taxi node, for a join suggested for that alone
local OFFSET_MIN_SECONDS = 3 -- seconds after the point of the bar a stop still landed, for the bar to show it later
local STOP_MIN_GAP_SECONDS = 3 -- seconds a taxi node must stay after the one before it on the bar
local STOP_MIN_SECONDS = 3 -- seconds a stop must move a taxi node on the bar to be suggested
local CHECKPOINT_MAX_SECONDS = 0.5 -- seconds each flight may get further off for a join that only moves where the node is reached

---Where a flight left the track of a flight that landed at a taxi node.
---@class SuggestLeft
---@field x number
---@field y number
---@field map number

---The flights past a taxi node from one node to another.
---@class SuggestJoin
---@field node number
---@field from number
---@field to number
---@field flights FlightAnalysis[]
---@field seen table<string, number> Flights per `last, first` flown.
---@field whole number Flights that flew all of both paths.
---@field divided table<number, number> Flights that left the track of one that landed, by last point flown of the arriving path.
---@field landed? number Seconds after take off of the latest stop asked for that still landed.
---@field went? number And of the earliest that went on past.
---@field leaves table<FlightAnalysis, SuggestLeft> Where each flight left the track of one that landed: where the route divides.

---@param ctx AnalysisContext
---@param common table
---@return table
return function(ctx, common)
	local util = ctx.util
	local printf = util.printf
	local format, concat = string.format, table.concat
	local abs, max, min = math.abs, math.max, math.min
	local override = common.override

	local joins = {}

	-- a copy of `NODE_JOINS[node]` with the join from `from` to `to` set, or removed
	---@param nodeJoins table<number, table<number, table<number, number[]|number>|number>>
	---@param node number
	---@param from number
	---@param to number
	---@param join? number[]|number
	---@return table<number, table<number, number[]|number>|number> ofNode
	local function withJoin(nodeJoins, node, from, to, join)
		local ofNode = {}
		for fromNode, toNodes in pairs(nodeJoins[node] or {}) do
			if type(toNodes) == "table" then
				local copy = {}
				for toNode, value in pairs(toNodes) do
					copy[toNode] = value
				end
				ofNode[fromNode] = copy
			else
				ofNode[fromNode] = toNodes
			end
		end
		if type(ofNode[from]) ~= "table" then
			ofNode[from] = {}
		end
		ofNode[from][to] = join
		return ofNode
	end

	local diverge = dofile(ctx.dir .. "/src/analysis/diverge.lua") -- loaded once: it remembers the tracks it compared

	-- by taxi node and the nodes flown from and to
	---@param analyses FlightAnalysis[]
	---@return table<string, SuggestJoin> byKey
	---@return string[] order
	local function collectJoins(analyses)
		local byKey, order = {}, {} ---@type table<string, SuggestJoin>, string[]
		local findDivergence, findWindow = diverge(analyses)
		for _, a in ipairs(analyses) do
			local geometry = a:geometry()
			if not a.incomplete and #a.track >= 2 and a.record.area and geometry then
				-- with the taxi nodes the game left out of the route
				local route = a:flownNodes()
				for k = 2, #route - 1 do
					local from, node, to = route[k - 1], route[k], route[k + 1]
					local arriving = a.data.paths[from] and a.data.paths[from][node]
					local leaving = a.data.paths[node] and a.data.paths[node][to]
					if arriving and leaving then
						local key = format("%d %d %d", node, from, to)
						local join = byKey[key]
						if not join then
							join = { node = node, from = from, to = to, flights = {}, seen = {}, whole = 0, leaves = {}, divided = {} }
							join.landed, join.went = findWindow(from, node, to)
							byKey[key] = join
							order[#order + 1] = key
						end
						-- once per flight, also if it passes more than once
						if join.flights[#join.flights] ~= a then
							join.flights[#join.flights + 1] = a
							-- the route divides at the last arriving point flown, if a flight that landed there shows it
							local split = findDivergence(a, from, node)
							-- stops asked for bound it: one that landed was before it, one that did not was after
							-- (the routes are seen parting a little before the game stops allowing a stop)
							local limit = split and split.seconds + DIVERGE_SLACK_SECONDS or nil
							local landed, went = findWindow(from, node, to)
							if landed then
								limit = math.max(limit or -math.huge, landed + a.start)
							end
							if limit and went then
								limit = math.min(limit, went + a.start)
							end
							if split then
								local sample = a.track[split.sample]
								join.leaves[a] = { x = sample.x, y = sample.y, map = sample.map }
								local divided = a:flownJoin(arriving, leaving, limit)
								if divided then
									join.divided[divided] = (join.divided[divided] or 0) + 1
								end
							end
							-- the join is how the corner was flown; the stop limit only goes into stops and offsets
							local last, first, whole = a:flownJoin(arriving, leaving)
							local flown = last and format("%d, %d", last, first) or "?"
							join.seen[flown] = (join.seen[flown] or 0) + 1
							join.whole = join.whole + (whole and 1 or 0)
						end
					end
				end
			end
		end
		table.sort(order)
		return byKey, order
	end

	-- Makes the simulation pass both ends of a path as its flights did, where they all agree.
	---@param lib TaxiTimerLib-1.0
	---@param analyses FlightAnalysis[]
	---@param from number
	---@param to number
	---@return fun() restore
	function joins.flownAtEnds(lib, analyses, from, to)
		local restores = {} ---@type (fun())[]
		local byKey, order = collectJoins(analyses)
		for _, key in ipairs(order) do
			local join = byKey[key]
			if (join.node == from and join.to == to) or (join.node == to and join.from == from) then
				local seen, flights = next(join.seen)
				local last, first = (seen or ""):match("^(%d+), (%d+)$")
				if flights == #join.flights and last and tonumber(last) > 1 then
					restores[#restores + 1] = override(lib.Sim, "NODE_JOINS", join.node, withJoin(lib.Sim.NODE_JOINS, join.node, join.from, join.to, { tonumber(last), tonumber(first) }))
				end
			end
		end
		return function()
			for i = #restores, 1, -1 do
				restores[i]()
			end
		end
	end

	-- yards the simulated distance is off from what the flights flew, in all
	---@param lib TaxiTimerLib-1.0
	---@param flights FlightAnalysis[]
	---@return number yards
	local function yardsOff(lib, flights)
		local yards = 0
		for _, a in ipairs(flights) do
			local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
			for i, id in ipairs(a.record.route) do
				nodes[i] = { nodeID = id }
			end
			local geometry = lib.GetFlightGeometry(nodes, nil, nil, a.record.trips)
			yards = yards + (a.hasOverride and 0 or abs(a.travelled - geometry.distance))
		end
		return yards
	end

	-- Over all paths of the flights: a path the join moves the simulation away from did not get closer.
	---@param flights FlightAnalysis[]
	---@return number seconds
	---@return number whole As whole flights.
	local function pathsOff(flights)
		local seconds, all = 0, 0
		for _, a in ipairs(flights) do
			local paths, whole = a:pathsOff()
			seconds, all = seconds + (paths or whole or 0), all + (whole or 0)
		end
		return seconds, all
	end

	-- yards from the flights to where the simulation reaches a taxi node (the checkpoint of the bar), in all
	---@param lib TaxiTimerLib-1.0
	---@param flights FlightAnalysis[]
	---@param node number
	---@param leaves table<FlightAnalysis, SuggestLeft> Where flights left the track of one that landed; others go by their own track.
	---@return number yards
	local function checkpointAway(lib, flights, node, leaves)
		local total = 0
		for _, a in ipairs(flights) do
			if not a.noPosition then
				local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
				for i, id in ipairs(a.record.route) do
					nodes[i] = { nodeID = id }
				end
				local info = lib.GetFlightInfoFromGeometry(lib.GetFlightGeometry(nodes, nil, nil, a.record.trips), a.record.area, a.record.speedModifier)
				local checkpoints = info and lib.GetFlightCheckpoints(info) or {}
				for k = 2, #checkpoints - 1 do
					local point = checkpoints[k].nodeID == node and info and info.points[checkpoints[k].pointIndex]
					if point then
						local leaves_ = leaves[a]
						if leaves_ and a:sameMap(leaves_.map, point.map) then
							total = total + math.sqrt((leaves_.x - point.x) ^ 2 + (leaves_.y - point.y) ^ 2)
						else
							total = total + a:distanceToTrack(point.x, point.y, point.map)
						end
					end
				end
			end
		end
		return total
	end

	-- the line for a join the flights fit better, or for an entry no longer needed
	---@param lib TaxiTimerLib-1.0
	---@param join SuggestJoin
	---@param lines string[]
	---@param kept (fun())[] Undo of what is suggested: it stays in place so two changes are not suggested for one effect.
	---@param excepted table<number, boolean> Suggested for `RETRACE_EXCEPTIONS`.
	---@param candidates string[] Too little to suggest on their own.
	---@return number now Seconds off now.
	---@return number? with And with what was flown.
	---@return number[]? has What the sim file has.
	---@return string name
	local function suggestJoin(lib, join, lines, kept, excepted, candidates)
		local node, from, to = join.node, join.from, join.to
		local count = #join.flights
		local has = lib.Sim.NODE_JOINS[node] and lib.Sim.NODE_JOINS[node][from] and lib.Sim.NODE_JOINS[node][from][to]
		local name = format("%s, flying from %s to %s", join.flights[1].data.nodeName(node), join.flights[1].data.nodeName(from), join.flights[1].data.nodeName(to))
		local plural = count == 1 and "" or "s"

		-- what all of the flights flew, if they agree
		local flown ---@type string?
		for seen, flights in pairs(join.seen) do
			if flights == count and seen ~= "?" then
				flown = seen
			end
		end

		local nowYards = yardsOff(lib, join.flights)
		local now, nowWhole = pathsOff(join.flights)
		local nowAway = checkpointAway(lib, join.flights, node, join.leaves)
		local nowTrack = checkpointAway(lib, join.flights, node, {})
		local with ---@type number?
		-- leaving the arriving path at its first point would put the node on the one before it on the bar
		if flown and flown:match("^1, ") then
			flown = nil
		end
		-- the last points seen may only have been neared in passing: tried without them too
		if flown then
			local seenLast, seenFirst = flown:match("^(%d+), (%d+)$")
			local data = join.flights[1].data
			local leaving = data.pathPoints[data.paths[node][to]]
			local best = math.huge
			for trim = 0, (JOIN_TRIM_POINTS + 1) ^ 2 - 1 do
				local last, first = tonumber(seenLast) - trim % (JOIN_TRIM_POINTS + 1), tonumber(seenFirst) + math.floor(trim / (JOIN_TRIM_POINTS + 1))
				if last > 1 and first <= #leaving then
					local restore = override(lib.Sim, "NODE_JOINS", node, withJoin(lib.Sim.NODE_JOINS, node, from, to, { last, first }))
					local seconds = pathsOff(join.flights)
					restore()
					if seconds < best - (trim > 0 and JOIN_MIN_SECONDS or 0) then
						best, flown = seconds, format("%d, %d", last, first)
					end
				end
			end
		end
		if flown and not (has and format("%d, %d", has[1], has[2]) == flown) then
			local last, first = flown:match("^(%d+), (%d+)$")
			local flownJoin = withJoin(lib.Sim.NODE_JOINS, node, from, to, { tonumber(last), tonumber(first) })
			local restore = override(lib.Sim, "NODE_JOINS", node, flownJoin)
			local withYards = yardsOff(lib, join.flights)
			local withWhole
			with, withWhole = pathsOff(join.flights)
			local withAway = checkpointAway(lib, join.flights, node, join.leaves)
			local withTrack = checkpointAway(lib, join.flights, node, {})
			restore()
			-- closer on the paths, not worse as a whole nor further from the flown distance: else it covers for something
			local closer = now - with >= JOIN_MIN_SECONDS and withWhole <= nowWhole + JOIN_MIN_SECONDS and withYards - nowYards <= JOIN_YARDS * count
			-- or the taxi node is now reached where the flights were, with the time not worse
			-- where the route divides before the node the track says so: a stop puts the node there
			if not (nowAway >= CHECKPOINT_MIN_YARDS * count and withAway < CHECKPOINT_MIN_YARDS * count) then
				nowAway, withAway = nowTrack, withTrack
			end
			local reached = not closer and nowAway >= CHECKPOINT_MIN_YARDS * count and withAway < CHECKPOINT_MIN_YARDS * count and withAway <= nowAway / 2 and with - now <= CHECKPOINT_MAX_SECONDS * count
			-- flown into and back out whole: only needs excepting from the retrace rule
			local excepts = false
			if join.whole == count and closer and not lib.Sim.RETRACE_EXCEPTIONS[node] then
				local restoreException = override(lib.Sim, "RETRACE_EXCEPTIONS", node, true)
				excepts = pathsOff(join.flights) - with < JOIN_MIN_SECONDS
				restoreException()
			end
			if excepts then
				kept[#kept + 1] = override(lib.Sim, "RETRACE_EXCEPTIONS", node, true)
				if not excepted[node] then
					excepted[node] = true
					lines[#lines + 1] = format("    add to RETRACE_EXCEPTIONS:    [%d] = true, -- %s (flown into and back out whole)", node, join.flights[1].data.nodeName(node))
				end
				lines[#lines + 1] = format("      %d flight%s from %s to %s, %.0f sec closer each with it", count, plural, join.flights[1].data.nodeName(from), join.flights[1].data.nodeName(to), (now - with) / count)
			elseif closer or reached then
				kept[#kept + 1] = override(lib.Sim, "NODE_JOINS", node, flownJoin)
				local because = closer and format("%.1f sec closer each with it on their paths", (now - with) / count) or format("the taxi node is reached %.0f yd from the flights without it and %.0f yd with it", nowAway / count, withAway / count)
				lines[#lines + 1] = format("    %s NODE_JOINS:    [%d] = { [%d] = { [%d] = { %s } } }, -- %s (%d flight%s, %s%s)", has and "change in" or "add to", node, from, to, flown, name, count, plural, because, common.thinNote(count))
			elseif with < now - 0.05 then
				candidates[#candidates + 1] = format("    %s NODE_JOINS:    [%d] = { [%d] = { [%d] = { %s } } }, -- %s (%d flight%s, %.1f sec closer each with it, %s)", has and "change in" or "add to", node, from, to, flown, name, count, plural, (now - with) / count, common.SMALL)
			end
		elseif has and not flown then
			-- the flights do not show how they flew it: the entry stays only if it brings them closer
			local restore = override(lib.Sim, "NODE_JOINS", node, withJoin(lib.Sim.NODE_JOINS, node, from, to, nil))
			local without = pathsOff(join.flights)
			local withoutAway = checkpointAway(lib, join.flights, node, join.leaves)
			local withoutTrack = checkpointAway(lib, join.flights, node, {})
			restore()
			if without - now < JOIN_MIN_SECONDS and withoutAway - nowAway < CHECKPOINT_MIN_YARDS * count and withoutTrack - nowTrack < CHECKPOINT_MIN_YARDS * count then
				kept[#kept + 1] = override(lib.Sim, "NODE_JOINS", node, withJoin(lib.Sim.NODE_JOINS, node, from, to, nil))
				lines[#lines + 1] = format("    remove from NODE_JOINS:    [%d] = { [%d] = { [%d] = ... } } -- %s (the %d flight%s past it are as close without it%s)", node, from, to, name, count, plural, common.thinNote(count))
			end
		end
		return now, with, has, name
	end

	-- when the bar has the taxi node, when the flight was closest to that point, and how far
	---@param lib TaxiTimerLib-1.0
	---@param a FlightAnalysis
	---@param node number
	---@return number? simulated
	---@return number? flown
	---@return number? yards
	---@return number? gap Seconds after the node before it on the bar.
	local function checkpointTimes(lib, a, node)
		local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
		for i, id in ipairs(a.record.route) do
			nodes[i] = { nodeID = id }
		end
		local info = lib.GetFlightInfoFromGeometry(lib.GetFlightGeometry(nodes, nil, nil, a.record.trips), a.record.area, a.record.speedModifier)
		local checkpoints = info and lib.GetFlightCheckpoints(info) or {}
		for k = 2, #checkpoints - 1 do
			local point = checkpoints[k].nodeID == node and info and info.points[checkpoints[k].pointIndex]
			if point then
				local at, yards = a:closestTo(point)
				return checkpoints[k].time - checkpoints[k].offset, at and (at - a.start), yards, checkpoints[k].time - checkpoints[k - 1].time
			end
		end
	end

	-- seconds between the point of the bar for a taxi node and the flights near it, and how many those are
	---@param lib TaxiTimerLib-1.0
	---@param flights FlightAnalysis[]
	---@param node number
	---@return number seconds
	---@return number reached
	local function stopOff(lib, flights, node)
		local seconds, reached = 0, 0
		for _, a in ipairs(flights) do
			local simulated, flown, yards = checkpointTimes(lib, a, node)
			if simulated and flown and yards and yards <= a.far then
				seconds, reached = seconds + abs(flown - simulated), reached + 1
			end
		end
		return seconds, reached
	end

	-- a stop is added and kept for bringing the flights closer to where the bar shows the node
	---@param flights number
	---@param withSeconds number
	---@param withReached number
	---@param withoutSeconds number
	---@param withoutReached number
	---@return boolean
	local function stopHelps(flights, withSeconds, withReached, withoutSeconds, withoutReached)
		return withReached > withoutReached or withoutSeconds - withSeconds >= STOP_MIN_SECONDS * flights
	end

	---A taxi node flown past that the bar should show elsewhere.
	---@class SuggestStop
	---@field node number
	---@field from number
	---@field to number
	---@field point number The last point of the arriving path it is shown at.
	---@field has boolean If the sim file has another.
	---@field nodeName string
	---@field fromName string
	---@field toName string
	---@field text string What the flights say, for the line.

	---The stop the sim file has for this way past a taxi node.
	---@param lib TaxiTimerLib-1.0
	---@param node number
	---@param from number
	---@param to number
	---@return number? point
	local function stopOf(lib, node, from, to)
		local ofFrom = lib.Sim.NODE_STOPS[node] and lib.Sim.NODE_STOPS[node][from]
		if type(ofFrom) == "number" then
			return ofFrom
		end
		return ofFrom and ofFrom[to] or nil
	end

	-- a stop where flights that left the track of one that landed show the route divides before the point of the bar
	---@param lib TaxiTimerLib-1.0
	---@param join SuggestJoin
	---@return SuggestStop?
	local function suggestStop(lib, join)
		local node, from, to = join.node, join.from, join.to
		local has = lib.Sim.NODE_JOINS[node] and lib.Sim.NODE_JOINS[node][from] and lib.Sim.NODE_JOINS[node][from][to]
		local count = 0
		for _ in pairs(join.leaves) do
			count = count + 1
		end
		-- the flights that left the track agree on where, and the flights that landed show it
		local point, agree = nil, 0 ---@type number?, number
		for divided, flights in pairs(join.divided) do
			if flights > agree then
				point, agree = divided, flights
			end
		end
		if has or count == 0 or not point or agree < count then
			return
		end
		local stops = stopOf(lib, node, from, to)
		if stops == point then
			return
		end
		local flights = {} ---@type FlightAnalysis[]
		for _, a in ipairs(join.flights) do
			if join.leaves[a] then
				flights[#flights + 1] = a
			end
		end
		local moved, closerNow, closerWith = 0, 0, 0 -- seconds the bar moves it (earlier is negative), and the flights were from it
		local before = {} ---@type number[]
		for i, a in ipairs(flights) do
			local simulated, flown, yards = checkpointTimes(lib, a, node)
			before[i] = simulated or 0
			-- a flight at the point of the bar on time shows the bar is right
			if simulated and flown and yards and yards <= a.far and math.abs(flown - simulated) < STOP_MIN_SECONDS then
				return
			end
			closerNow = closerNow + (simulated and flown and math.abs(flown - simulated) or 0)
		end
		local nearNow, reachedNow = stopOff(lib, flights, node)
		local restore = override(lib.Sim, "NODE_STOPS", node, withJoin(lib.Sim.NODE_STOPS, node, from, to, point))
		local tooClose = false
		for i, a in ipairs(flights) do
			local simulated, flown, _, gap = checkpointTimes(lib, a, node)
			moved = moved + (simulated and simulated - before[i] or 0)
			closerWith = closerWith + (simulated and flown and math.abs(flown - simulated) or 0)
			-- a taxi node cannot be where the one before it is, or before it
			tooClose = tooClose or (gap ~= nil and gap < STOP_MIN_GAP_SECONDS)
		end
		local nearWith, reachedWith = stopOff(lib, flights, node)
		restore()
		if tooClose then
			return
		end
		-- only a stop that would be kept, or it is removed the next time
		if math.abs(moved / count) >= STOP_MIN_SECONDS and closerWith < closerNow and stopHelps(#flights, nearWith, reachedWith, nearNow, reachedNow) then
			local a = flights[1]
			return {
				node = node,
				from = from,
				to = to,
				point = point,
				has = stops ~= nil,
				nodeName = a.data.nodeName(node),
				fromName = a.data.nodeName(from),
				toName = a.data.nodeName(to),
				text = format("%d flight%s that went past it, with one that landed there: the bar shows it %.0f sec %s with it, and the flights were %.0f sec from it before and %.0f sec with it", count, count == 1 and "" or "s", math.abs(moved / count), moved < 0 and "earlier" or "later", closerNow / count, closerWith / count),
			}
		end
	end

	-- a stop the flights are as close to the bar without: a join or other speeds now put the node there
	---@param lib TaxiTimerLib-1.0
	---@param join SuggestJoin
	---@param lines string[]
	---@param kept (fun())[]
	local function staleStop(lib, join, lines, kept)
		local node, from, to = join.node, join.from, join.to
		local ofFrom = lib.Sim.NODE_STOPS[node] and lib.Sim.NODE_STOPS[node][from]
		-- only stops for one way of going on: those for all ways cover more flights
		if type(ofFrom) ~= "table" or ofFrom[to] == nil then
			return
		end
		local flights = {} ---@type FlightAnalysis[]
		for _, a in ipairs(join.flights) do
			if join.leaves[a] then
				flights[#flights + 1] = a
			end
		end
		if #flights == 0 then
			return
		end
		local withSeconds, withReached = stopOff(lib, flights, node)
		local restore = override(lib.Sim, "NODE_STOPS", node, withJoin(lib.Sim.NODE_STOPS, node, from, to, nil))
		local withoutSeconds, withoutReached = stopOff(lib, flights, node)
		restore()
		if not stopHelps(#flights, withSeconds, withReached, withoutSeconds, withoutReached) then
			kept[#kept + 1] = override(lib.Sim, "NODE_STOPS", node, withJoin(lib.Sim.NODE_STOPS, node, from, to, nil))
			local a = flights[1]
			lines[#lines + 1] = format("    remove from NODE_STOPS:    [%d] = { [%d] = { [%d] = ... } } -- %s, flying from %s to %s (the %d flight%s past it are as close to it without it)", node, from, to, a.data.nodeName(node), a.data.nodeName(from), a.data.nodeName(to), #flights, #flights == 1 and "" or "s")
		end
	end

	-- the offset where a stop asked for after the point of the bar for the node still landed there
	---@param lib TaxiTimerLib-1.0
	---@param join SuggestJoin
	---@param lines string[]
	---@param kept (fun())[]
	local function suggestOffset(lib, join, lines, kept)
		local node, from, to = join.node, join.from, join.to
		if not join.landed then
			return
		end
		-- when the flights that passed were at the point of the bar
		local sum, count = 0, 0
		for _, a in ipairs(join.flights) do
			local _, flown, yards = checkpointTimes(lib, a, node)
			if flown and yards and yards <= a.far then
				sum, count = sum + flown, count + 1
			end
		end
		if count == 0 then
			return
		end
		local wanted = join.landed - sum / count
		-- not after where it was seen not to land
		if join.went then
			wanted = math.min(wanted, join.went - sum / count)
		end
		wanted = tonumber(format("%.1f", wanted)) or wanted
		local ofFrom = lib.Sim.NODE_STOP_OFFSETS[node] and lib.Sim.NODE_STOP_OFFSETS[node][from]
		local has = type(ofFrom) == "number" and ofFrom or (ofFrom and ofFrom[to]) or 0
		if wanted < OFFSET_MIN_SECONDS then
			-- no longer needed: the bar already has the node where a stop can still be asked for
			if has ~= 0 then
				kept[#kept + 1] = override(lib.Sim, "NODE_STOP_OFFSETS", node, withJoin(lib.Sim.NODE_STOP_OFFSETS, node, from, to, nil))
				local a = join.flights[1]
				lines[#lines + 1] = format("    remove from NODE_STOP_OFFSETS:    [%d] = { [%d] = { [%d] = ... } } -- %s, flying from %s to %s (the bar shows the taxi node where a stop asked for %.1f sec after take off still landed already)", node, from, to, a.data.nodeName(node), a.data.nodeName(from), a.data.nodeName(to), join.landed)
			end
			return
		end
		if math.abs(wanted - has) < 1 then
			return
		end
		kept[#kept + 1] = override(lib.Sim, "NODE_STOP_OFFSETS", node, withJoin(lib.Sim.NODE_STOP_OFFSETS, node, from, to, wanted))
		local a = join.flights[1]
		lines[#lines + 1] = format("    %s NODE_STOP_OFFSETS:    [%d] = { [%d] = { [%d] = %.1f } }, -- %s, flying from %s to %s (a stop asked for %.1f sec after take off still landed there%s, and the flights were at the point of the bar %.1f sec after take off)", has ~= 0 and "change in" or "add to", node, from, to, wanted, a.data.nodeName(node), a.data.nodeName(from), a.data.nodeName(to), join.landed, join.went and format(", one asked for %.1f sec did not", join.went) or "", sum / count)
	end

	-- one line per way past a taxi node, or one for all ways where several agree on where the route divides
	---@param lib TaxiTimerLib-1.0
	---@param stops SuggestStop[]
	---@param lines string[]
	---@param kept (fun())[]
	local function stopLines(lib, stops, lines, kept)
		local byFrom, order = {}, {} ---@type table<string, SuggestStop[]>, string[]
		for _, stop in ipairs(stops) do
			local key = stop.node .. " " .. stop.from
			if not byFrom[key] then
				byFrom[key] = {}
				order[#order + 1] = key
			end
			table.insert(byFrom[key], stop)
		end
		for _, key in ipairs(order) do
			local group = byFrom[key]
			local first = group[1]
			local same = #group >= 2
			for _, stop in ipairs(group) do
				same = same and stop.point == first.point
			end
			if same then
				-- several destinations agree: the arriving path is flown to there by all
				local ofNode = withJoin(lib.Sim.NODE_STOPS, first.node, first.from, first.to, first.point)
				ofNode[first.from] = first.point
				kept[#kept + 1] = override(lib.Sim, "NODE_STOPS", first.node, ofNode)
				lines[#lines + 1] = format("    add to NODE_STOPS:    [%d] = { [%d] = %d }, -- %s, flying from %s to any taxi node (%d of the ways of going on agree: %s)", first.node, first.from, first.point, first.nodeName, first.fromName, #group, first.text)
			else
				for _, stop in ipairs(group) do
					kept[#kept + 1] = override(lib.Sim, "NODE_STOPS", stop.node, withJoin(lib.Sim.NODE_STOPS, stop.node, stop.from, stop.to, stop.point))
					lines[#lines + 1] = format("    %s NODE_STOPS:    [%d] = { [%d] = { [%d] = %d } }, -- %s, flying from %s to %s (%s)", stop.has and "change in" or "add to", stop.node, stop.from, stop.to, stop.point, stop.nodeName, stop.fromName, stop.toName, stop.text)
				end
			end
		end
	end

	-- the lines where flights passed a taxi node another way than the simulation
	---@param lib TaxiTimerLib-1.0
	---@param analyses FlightAnalysis[]
	---@param list boolean If every taxi node flown past is listed.
	---@return string[] lines
	---@return string[] candidates Too little to suggest on their own.
	function joins.suggest(lib, analyses, list)
		local byKey, order = collectJoins(analyses)
		local lines, candidates = {}, {} ---@type string[], string[]
		local kept = {} ---@type (fun())[]
		local excepted = {} ---@type table<number, boolean>
		if list then
			print("\nThe taxi nodes that were flown past (last is the last point flown of the path arriving, first is the first point flown of the path leaving, off is the seconds each flight is off by now and would be with what was flown in NODE_JOINS)")
			print("  flights  last, first  off now   with  taxi node")
		end
		for _, key in ipairs(order) do
			local join = byKey[key]
			local now, with, has, name = suggestJoin(lib, join, lines, kept, excepted, candidates)
			if list then
				local count = #join.flights
				local seen = {}
				for _, what in ipairs(util.keys(join.seen)) do
					seen[#seen + 1] = join.seen[what] == count and what or format("%s (%d)", what, join.seen[what])
				end
				printf("  %7d  %-11s  %7.1f  %5s  %s%s\n", count, concat(seen, " / "), now / count, with and format("%.1f", with / count) or "", name, has and " [in NODE_JOINS]" or "")
			end
		end
		local stops = {} ---@type SuggestStop[]
		for _, key in ipairs(order) do
			local stop = suggestStop(lib, byKey[key])
			if stop then
				stops[#stops + 1] = stop
			else
				staleStop(lib, byKey[key], lines, kept)
			end
		end
		stopLines(lib, stops, lines, kept)
		for _, key in ipairs(order) do
			suggestOffset(lib, byKey[key], lines, kept)
		end
		for i = #kept, 1, -1 do
			kept[i]()
		end
		return lines, candidates
	end

	---One flight that passed a taxi node where the game could cut a stretch.
	---@class SuggestRetraceCase
	---@field analysis FlightAnalysis
	---@field node number
	---@field saved number
	---@field share number
	---@field seconds number
	---@field cut boolean

	-- flights past one taxi node where the retrace rule would cut something
	---@param lib TaxiTimerLib-1.0
	---@param analyses FlightAnalysis[]
	---@return SuggestRetraceCase[]
	local function retraceCases(lib, analyses)
		local cases = {} ---@type SuggestRetraceCase[]
		local keepExceptions, keepJoins = lib.Sim.RETRACE_EXCEPTIONS, lib.Sim.NODE_JOINS
		lib.Sim.RETRACE_EXCEPTIONS, lib.Sim.NODE_JOINS = {}, {}
		for _, a in ipairs(analyses) do
			local route = a.record.route or {}
			if not a.incomplete and not a.hasOverride and #route == 3 and #a.track >= 2 then
				local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
				for i, id in ipairs(route) do
					nodes[i] = { nodeID = id }
				end
				lib.Sim.SKIP_RETRACED = true
				local cutDistance = lib.GetFlightGeometry(nodes, nil, nil, a.record.trips).distance
				lib.Sim.SKIP_RETRACED = false
				local wholeDistance = lib.GetFlightGeometry(nodes, nil, nil, a.record.trips).distance
				lib.Sim.SKIP_RETRACED = true
				if wholeDistance - cutDistance > 1 then
					local saved = wholeDistance - cutDistance
					cases[#cases + 1] = {
						analysis = a,
						node = route[2],
						saved = saved,
						share = saved / wholeDistance * 100,
						seconds = saved / max(a.record.areaSpeed or lib.TAXI_SPEED_FALLBACK, 1),
						cut = abs(a.travelled - cutDistance) < abs(a.travelled - wholeDistance),
					}
				end
			end
		end
		lib.Sim.RETRACE_EXCEPTIONS, lib.Sim.NODE_JOINS = keepExceptions, keepJoins
		return cases
	end

	-- per measure, if one limit on what is saved tells the cuts from the rest
	---@param cases SuggestRetraceCase[]
	---@return string[] fits
	local function limitsThatFit(cases)
		local fits = {}
		for _, measure in ipairs({ { "yards", "saved" }, { "seconds", "seconds" }, { "share of the flight", "share" } }) do
			local maxCut, minWhole, maxWhole, minCut = -util.INF, util.INF, -util.INF, util.INF
			for _, case in ipairs(cases) do
				local value = case[measure[2]]
				if case.cut then
					maxCut, minCut = max(maxCut, value), min(minCut, value)
				else
					minWhole, maxWhole = min(minWhole, value), max(maxWhole, value)
				end
			end
			if maxCut < minWhole then
				fits[#fits + 1] = format("a cut saves less than the flights that were not cut (limit in %s between %.1f and %.1f)", measure[1], maxCut, minWhole)
			elseif maxWhole < minCut then
				fits[#fits + 1] = format("a cut saves more than the flights that were not cut (limit in %s between %.1f and %.1f)", measure[1], maxWhole, minCut)
			end
		end
		return fits
	end

	-- Lists what the retrace rule would cut and if the game cut it, to see if one limit in yards fits all taxi nodes
	-- or only `RETRACE_EXCEPTIONS` and `NODE_JOINS` can say.
	---@param lib TaxiTimerLib-1.0
	---@param analyses FlightAnalysis[]
	function joins.printRetraceCandidates(lib, analyses)
		if not lib.Sim.SKIP_RETRACED then
			return
		end
		local cases = retraceCases(lib, analyses)
		if #cases == 0 then
			return
		end
		table.sort(cases, function(x, y)
			return x.saved < y.saved
		end)
		print("\nThe taxi nodes where the game could cut a stretch where the paths run alongside each other (saved is the yards the cut saves)")
		print("  saved yd  seconds  % of flight  game      flight  taxi node")
		local nodes = {}
		for _, case in ipairs(cases) do
			printf("  %8.0f  %7.1f  %10.1f%%  %-8s  %6d  %s\n", case.saved, case.seconds, case.share, case.cut and "cut" or "flew all", case.analysis.index, case.analysis.data.nodeName(case.node))
			nodes[case.node] = true
		end
		local numNodes = 0
		for _ in pairs(nodes) do
			numNodes = numNodes + 1
		end
		local numCut = 0
		for _, case in ipairs(cases) do
			numCut = numCut + (case.cut and 1 or 0)
		end
		if numCut == 0 or numCut == #cases then
			print("  all of them went the same way, so there is nothing to tell them apart by yet")
			return
		end
		local fits = limitsThatFit(cases)
		if #fits == 0 then
			printf("  none of the yards, the seconds or the share of the flight that a cut saves tells the cuts from the flights that were not cut (%d flights, %d taxi nodes), so it is something else\n", #cases, numNodes)
		else
			for _, line in ipairs(fits) do
				printf("  %s\n", line)
			end
		end
	end

	return joins
end
