-- What the simulation of the addon says about a flight, going by the points it flies now, and the speeds the flight was seen to fly each path at.

---@param ctx AnalysisContext
---@param class FlightAnalysis
return function(ctx, class)
	---@class FlightAnalysis
	local Flight = class

	local abs, floor, max, min = math.abs, math.floor, math.max, math.min
	local LEG_MIN_SEEN = 0.8 -- share of the yards of a path that must be seen for what it is off by to count
	local LOOK_YARDS = 150 -- how far from the curve we can be and still be on it
	local LOOK_REACH = 1.5 -- times the speed we fly at is as far as we get between two looks
	local LOOK_SLACK = 30 -- yards more than that, for where we are not seen exactly
	local LOOK_NEAR = 10 -- yards nearer the curve we must be further along than could be flown to be put there
	local hypot = ctx.util.hypot

	-- The points the flight goes through and how far it is between them, from the simulation of the addon.
	---@return TaxiTimerLib-1.0_FlightGeometry?
	function Flight:geometry()
		if self._geometry == nil then
			local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
			for i, id in ipairs(self.record.route or {}) do
				nodes[i] = { nodeID = id }
			end
			local geometry = self.lib.GetFlightGeometry(nodes, nil, nil, self.record.trips)
			self._geometry = #geometry.points > 0 and geometry or false
		end
		return self._geometry or nil
	end

	-- The taxi nodes the flight goes past in the order they are flown, with the ones the game did not give as part of the route (the simulation finds them).
	---@return number[]
	function Flight:flownNodes()
		local geometry = self:geometry()
		local route = self.record.route or {}
		if not geometry then
			return route
		end
		local flown = { route[1] } ---@type number[]
		for i = 2, #route do
			local trip = geometry.trips[i - 1]
			for k = 2, trip and #trip or 0 do
				flown[#flown + 1] = trip[k]
			end
			if not trip or #trip < 2 then
				flown[#flown + 1] = route[i]
			end
		end
		return flown
	end

	-- how far along the curve each of its points is
	---@param lib TaxiTimerLib-1.0
	---@param curve TaxiTimerLib-1.0_Point[]
	---@return number[] along
	local function lengthAlong(lib, curve)
		local along = { 0 }
		for k = 2, #curve do
			along[k] = along[k - 1] + lib.GetDistance(curve[k - 1], curve[k])
		end
		return along
	end

	-- the points that are not at the same position as the point before them
	---@param points TaxiTimerLib-1.0_TaxiPathNode[]
	---@param starts number[]
	---@return number[] kept
	local function keptPoints(points, starts)
		local kept = {}
		for i = 1, #points do
			if i == 1 or starts[i] > starts[i - 1] then
				kept[#kept + 1] = i
			end
		end
		return kept
	end

	---A path of a flight, with the corner to the next one.
	---@class FlightLeg
	---@field path number
	---@field seen number The seconds the flight was seen on it, 0 where too little of it was seen to tell.
	---@field sim number The seconds the simulation gives for as much of it as was seen.
	---@field yards number The yards of it in the simulation.

	---One time we looked at where the flight was along a curve.
	---@class FlightLook
	---@field t number
	---@field along number How far along the curve we were.
	---@field speed number

	-- how far along the curve we were each time we looked
	---@param self FlightAnalysis
	---@param points TaxiTimerLib-1.0_TaxiPathNode[]
	---@param curve TaxiTimerLib-1.0_Point[]
	---@param along number[]
	---@return FlightLook[]
	local function lookAlong(self, points, curve, along)
		local seen = {}
		local at = 1
		local map = points[1].map
		local last ---@type FlightLook?
		for _, s in ipairs(self.track) do
			if self:sameMap(s.map, map) then
				-- where the curve turns back on itself the way out is as near as the way in, so we are not put further along than could be flown since the last look
				local reach = last and last.along + (s.t - last.t) * max(s.speed, last.speed) * LOOK_REACH + LOOK_SLACK
				local best, within
				for k = at, min(#curve - 1, at + 39) do
					local a, b = curve[k], curve[k + 1]
					local dx, dy = b.x - a.x, b.y - a.y
					local len = dx * dx + dy * dy
					local t = len > 0 and max(0, min(1, ((s.x - a.x) * dx + (s.y - a.y) * dy) / len)) or 0
					local distance = hypot(a.x + dx * t - s.x, a.y + dy * t - s.y)
					if not best or distance < best.distance - 0.000001 then
						best = { distance = distance, k = k, t = t }
					end
					if reach and along[k] + (along[k + 1] - along[k]) * t <= reach and (not within or distance < within.distance - 0.000001) then
						within = { distance = distance, k = k, t = t }
					end
				end
				-- much nearer to further along is a jump or a corner that was cut, and we are where we are nearest
				if within and within.distance <= best.distance + LOOK_NEAR then
					best = within
				end
				if best and best.distance <= LOOK_YARDS then
					at = best.k
					last = { t = s.t, along = along[at] + (along[at + 1] - along[at]) * best.t, speed = s.speed }
					if s.speed >= 1 then
						seen[#seen + 1] = last
					end
				end
			end
		end
		return seen
	end

	-- the speed each stretch between two points was flown at for most of it
	---@param self FlightAnalysis
	---@param points TaxiTimerLib-1.0_TaxiPathNode[]
	---@param starts number[]
	---@param along number[]
	---@param seen FlightLook[]
	---@param intervals FlownStretch[]
	---@param numBefore number
	local function setStretchSpeeds(self, points, starts, along, seen, intervals, numBefore)
		for i = 1, #points - 1 do
			local from, to = along[starts[i]], along[starts[i + 1]]
			local flown = {}
			for _, look in ipairs(seen) do
				if look.along >= from and look.along < to then
					flown[#flown + 1] = look.speed
				end
			end
			table.sort(flown)
			if #flown > 0 then
				intervals[numBefore + i].speed = self:roundSpeed(flown[floor(#flown / 2) + 1])
			end
		end
	end

	-- the speed when first seen is what the first point set, each change after it is what the point we passed between two looks set
	---@param self FlightAnalysis
	---@param kept number[]
	---@param starts number[]
	---@param along number[]
	---@param seen FlightLook[]
	---@return { [1]: number, [2]: number, [3]: boolean }[] changes `{ position among the kept points, speed, unsure }`
	local function speedChanges(self, kept, starts, along, seen)
		local changes = { { 1, self:roundSpeed(seen[1].speed), false } }
		local speed = seen[1].speed
		for i = 2, #seen do
			local a, b = seen[i - 1], seen[i]
			if abs(b.speed - speed) > 1.5 then
				local dt = b.t - a.t
				local tau = a.speed ~= b.speed and ((b.along - a.along) - b.speed * dt) / (a.speed - b.speed) or dt / 2
				local where = a.along + a.speed * max(0, min(dt, tau))
				local between, nearest = {}, nil
				for position, point in ipairs(kept) do
					local start = along[starts[point]]
					if start >= a.along - 12 and start <= b.along + 12 then
						between[#between + 1] = position
					end
					if not nearest or abs(start - where) < abs(along[starts[kept[nearest]]] - where) then
						nearest = position
					end
				end
				changes[#changes + 1] = { #between == 1 and between[1] or nearest, self:roundSpeed(b.speed), #between ~= 1 }
				speed = b.speed
			end
		end
		return changes
	end

	-- what was seen of each path the points are on: the speeds it was flown at, which of its points were flown, and the seconds and yards flown on it
	---@param points TaxiTimerLib-1.0_TaxiPathNode[]
	---@param kept number[]
	---@param starts number[]
	---@param along number[]
	---@param seen FlightLook[]
	---@param changes { [1]: number, [2]: number, [3]: boolean }[]
	---@param paths table<number, PathObservation>
	local function recordPaths(points, kept, starts, along, seen, changes, paths)
		for position, point in ipairs(kept) do
			local p = points[point]
			local info = paths[p.pathId]
			if not info then
				info = { speeds = {}, first = p.index, last = p.index, unsure = {}, time = 0, distance = 0 }
				paths[p.pathId] = info
				-- the first point of a path we fly is flown at the speed set before we got to it
				for _, change in ipairs(changes) do
					if change[1] <= position then
						info.speeds[p.index] = change[2]
					end
				end
			end
			info.last = p.index
		end
		-- the seconds and yards flown on each path
		for i = 2, #seen do
			local position = 1
			for pos, point in ipairs(kept) do
				if along[starts[point]] <= seen[i - 1].along then
					position = pos
				end
			end
			local info = paths[points[kept[position]].pathId]
			info.time = info.time + seen[i].t - seen[i - 1].t
			info.distance = info.distance + seen[i].along - seen[i - 1].along
		end
		for _, change in ipairs(changes) do
			local p = points[kept[change[1]]]
			local info = paths[p.pathId]
			info.speeds[p.index] = change[2]
			if change[3] then
				info.unsure[#info.unsure + 1] = p.index
			end
		end
	end

	---@param self FlightAnalysis
	---@param points TaxiTimerLib-1.0_TaxiPathNode[]
	---@param curve TaxiTimerLib-1.0_Point[]
	---@param starts number[]
	---@param intervals FlownStretch[]
	---@param numBefore number
	---@param paths table<number, PathObservation>
	---@param shares table<number, number>
	local function observeSegment(self, points, curve, starts, intervals, numBefore, paths, shares)
		local along = lengthAlong(self.lib, curve)
		local kept = keptPoints(points, starts)
		local seen = lookAlong(self, points, curve, along)
		-- the speeds of the sim file are the ones before the share of a path the flight has flown on from
		local point = 1
		for _, look in ipairs(seen) do
			while points[point + 1] and along[starts[point + 1]] <= look.along do
				point = point + 1
			end
			look.speed = look.speed / shares[points[point].pathId]
		end
		setStretchSpeeds(self, points, starts, along, seen, intervals, numBefore)
		if #seen == 0 then
			return
		end
		local changes = speedChanges(self, kept, starts, along, seen)
		recordPaths(points, kept, starts, along, seen, changes, paths)
	end

	---@param self FlightAnalysis
	---@param geometry TaxiTimerLib-1.0_FlightGeometry
	---@return table<number, PathObservation> paths
	---@return FlownStretch[] intervals
	local function observeGeometry(self, geometry)
		local lib = self.lib
		local paths, intervals = {}, {}
		local numBefore = 0
		local shares = lib.GetPathShares(geometry.points)
		for _, segment in ipairs(geometry.segments) do
			local points = segment.points
			local lengths = segment.intervals or {}
			for i = 1, #points - 1 do
				intervals[numBefore + i] = { path = points[i].pathId, point = points[i].index, yards = lengths[i] or 0 }
			end
			local curve, starts = lib.CatmullPath(points)
			if #curve >= 2 and #points >= 2 then
				observeSegment(self, points, curve, starts, intervals, numBefore, paths, shares)
			end
			-- the stretches of the next segment come after the stretches between the points of this one
			numBefore = numBefore + max(0, #points - 1)
		end
		return paths, intervals
	end

	-- the speed flown from each point where the speed changed, as `{ [path id] = { speeds = { [point index] = speed }, first, last, unsure, time, distance } }`, and a list of the stretches between the points of the flight in the order they are flown
	-- the stretches are `{ path, point, yards, speed }` where the speed is the speed flown for most of it to the nearest 5, or nil if we did not see it
	-- the game changes the speed as it passes a point, so where we were when the speed changed tells us which point it was
	---@return table<number, PathObservation> paths
	---@return FlownStretch[] intervals
	function Flight:observe()
		if self._observed then
			return self._observed.paths, self._observed.intervals
		end
		local geometry = not self.noPosition and self:geometry() or nil
		local paths, intervals = {}, {}
		if geometry then
			paths, intervals = observeGeometry(self, geometry)
		end
		self._observed = { paths = paths, intervals = intervals }
		return paths, intervals
	end

	-- Where the time of the flight goes with the tables the simulation has now: the seconds seen on each path it flew and the seconds the simulation gives for it, in the order they are flown.
	-- A path has the corner to the next one with it. Not kept, as it is asked for with changes to the simulation in place.
	---@return FlightLeg[]? legs Nothing where the game gave no positions or the simulation has no flight for the route.
	---@return number? rest The seconds of the flight that are not on a path that was seen, less the seconds the simulation gives for that.
	---@return number? whole The seconds the whole flight is off by.
	function Flight:legs()
		if self.noPosition or not self.record.area or not self.record.route then
			return
		end
		local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
		for i, id in ipairs(self.record.route) do
			nodes[i] = { nodeID = id }
		end
		local geometry = self.lib.GetFlightGeometry(nodes, nil, nil, self.record.trips)
		local info = self.lib.GetFlightInfoFromGeometry(geometry, self.record.area, self.record.speedModifier)
		if not info then
			return
		end
		local seen = observeGeometry(self, geometry)
		local legs, byPath = {}, {} ---@type FlightLeg[], table<number, FlightLeg>
		local step = 0
		for _, segment in ipairs(info.segments) do
			for i = 1, #segment.points - 1 do
				step = step + 1
				local path = segment.points[i].pathId
				local leg = byPath[path]
				if not leg then
					leg = { path = path, seen = seen[path] and seen[path].time or 0, sim = 0, yards = 0 }
					byPath[path] = leg
					legs[#legs + 1] = leg
				end
				leg.sim = leg.sim + info.steps[step].distance / info.steps[step].speed
				leg.yards = leg.yards + info.steps[step].distance
			end
		end
		-- the seconds of the simulation are for as much of the path as was seen, and a path that was mostly not seen tells nothing
		-- what is left of the flight is compared as one, so the simulation flying where the flight was not is not lost
		local rest = (self.actual - self.jumpTime) - info.duration
		for _, leg in ipairs(legs) do
			local share = leg.yards > 0 and seen[leg.path] and seen[leg.path].distance / leg.yards or 0
			if share < LEG_MIN_SEEN then
				leg.seen = 0
			else
				leg.sim = leg.sim * min(share, 1)
				rest = rest - (leg.seen - leg.sim)
			end
		end
		return legs, rest, abs(self.actual - self.jumpTime - info.duration)
	end

	-- The seconds the paths of the flight are off by in all, with the tables the simulation has now.
	-- This is what a change is judged by: the time of the whole flight can be right while its paths are not, where one is too long and another too short.
	-- It is never less than what the whole flight is off by.
	---@return number? seconds Nothing where no path of it was seen.
	---@return number? whole What the whole flight is off by, which a change is not to make worse either: where a path ends is not seen as well as how long the flight took.
	function Flight:pathsOff()
		local legs, rest, whole = self:legs()
		local off, any = 0, false
		for _, leg in ipairs(legs or {}) do
			if leg.seen > 0 then
				off, any = off + abs(leg.seen - leg.sim), true
			end
		end
		return any and off + abs(rest or 0) or nil, whole
	end
end

