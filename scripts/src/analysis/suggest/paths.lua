-- Paths that need speeds of their own (`PATH_SPEEDS`); one flight is enough if the flights on the path get closer.
-- Slow ends where a flight took off or landed are `PATH_RAMPS`: the game does not slow at a taxi node it passes.

local PATH_MIN_NET_SECONDS = 0.5 -- seconds the flights must get closer in all on a path for its line to stay; samples are a second apart
local PATH_MIN_SEEN = 0.6 -- share of a path that must be seen for it to get speeds of its own
local PATH_CONFIRMED_SECONDS = 2 -- seconds two or more flights must each be off, alike, for the points of its speed changes to be sure
local FLY_ALONE = "Fly it on its own (not passing through its ends) to get all of it" -- asked where a path was only seen in part
local FLOWN_ALONE = "It was flown on its own too, so there is no flight to ask for"
local PATH_LEAST_SECONDS = 1 -- seconds off on a path for it to be looked at: what samples a second apart can tell
local AGREE_RAMP_POINTS = 3 -- points at each end where two flights may differ by a step of speed: ramps go by time
local AGREE_RAMP_SPEED = 10 -- the most they may differ there, in speed
local TRANSIT_SKIP_POINTS = 3 -- points next to a pass-through taxi node that are not flown: the flight is past before it has them
local RAMP_MAX_POINTS = 6 -- points at one end that can be a ramp: a longer slow stretch is a slow part of the path
local SHAPE_MIN_SECONDS = 0.5 -- seconds closer for slow ends to be written another way than the one flight gives

---The path suggestions over all the taxi maps of a game.
---@class SuggestPaths
---@field lines table<number, string> By path.
---@field notes table<number, string> For a path that is not suggested.
---@field order number[] Paths in the order suggested.
---@field new table<number, table<number, number>|false> What each line sets, `false` to remove it.
---@field support table<number, number> Flights that flew enough of each path to tell.
---@field rampLines table<number, string> The ramp line of each path.
---@field newRamps table<number, TaxiTimerLib-1.0_PathRamp|false> What each ramp line sets, `false` to remove it.
---@field alone table<number, table> A flight of only that path (a `SuggestPathFlight`) that was close to the taxi map speeds.
---@field passed table<number, FlightAnalysis> The flight that passed through part of a path and found it off.
---@field inPart table<number, boolean> Paths a flight of a part of them is off on.
---@field was table<number, { speeds: table<number, number>?, ramp: TaxiTimerLib-1.0_PathRamp? }> What the sim file has.
---@field flownAtEnds? fun(from: number, to: number): fun() Makes the simulation pass the ends of a path as flown, returns the undo.
---@field ends table<number, SuggestEnds> A flight of only that path, to see if flights passing through fly its slow ends too.

---What a flight that took off and landed on a path flew of it.
---@class SuggestEnds
---@field flight FlightAnalysis
---@field spread table<number, number> Speed flown from each point.
---@field cruise number
---@field first number First point flown.
---@field last number Last point flown.
---@field count number Points of the path.

---The stretches one flight flew of a path, with the seconds the taxi map speeds give them.
---@alias SuggestStretches { interval: FlownStretch, step: table?, share: number }[]

---@param ctx AnalysisContext
---@param common table
---@return table
return function(ctx, common)
	local util = ctx.util
	local format, concat = string.format, table.concat
	local abs, floor, max, min = math.abs, math.floor, math.max, math.min
	local override, spreadSpeeds, sameSpread = common.override, common.spreadSpeeds, common.sameSpread

	local paths = {}

	---@return SuggestPaths
	function paths.new()
		return { lines = {}, notes = {}, order = {}, new = {}, rampLines = {}, newRamps = {}, support = {}, alone = {}, passed = {}, ends = {}, inPart = {}, was = {} }
	end

	-- Going by the points both have a speed for.
	---@param a table<number, number>
	---@param b table<number, number>
	---@param skipA? number
	---@param skipB? number
	---@return boolean
	local function agreeSpread(a, b, skipA, skipB)
		local points = {}
		for point in pairs(a) do
			-- a flight that ended mid path has its own speed at its last point, not one the path sets
			if b[point] ~= nil and point ~= skipA and point ~= skipB then
				points[#points + 1] = point
			end
		end
		table.sort(points)
		for i, point in ipairs(points) do
			-- ramps go by time, so the point of a change differs by one between flights: a step off is fine there
			local atEnds = i <= AGREE_RAMP_POINTS or i > #points - AGREE_RAMP_POINTS
			if abs(a[point] - b[point]) > (atEnds and AGREE_RAMP_SPEED or 0) then
				return false
			end
		end
		return #points > 0
	end

	---@param lib TaxiTimerLib-1.0
	---@param intervals FlownStretch[]
	---@param without TaxiTimerLib-1.0_FlightInfo
	---@return table<number, SuggestStretches>
	local function stretchesByPath(lib, intervals, without)
		local byPath = {}
		local shares = lib.GetPathShares(without.points)
		for i, interval in ipairs(intervals) do
			local list = byPath[interval.path]
			if not list then
				list = {}
				byPath[interval.path] = list
			end
			list[#list + 1] = { interval = interval, step = without.steps[i], share = shares[interval.path] or 1 }
		end
		return byPath
	end

	-- seconds flown and seconds the taxi map speeds give, with the yards seen
	-- unseen stretches (a map change, too far away) are left out, callers scale up to the whole path
	---@param stretches SuggestStretches
	---@param scale number
	---@param modifier? number The flight's speed bonus: observed speeds are without it, the steps with it.
	---@return number observed
	---@return number predicted
	---@return number seenYards
	---@return number totalYards
	local function totals(stretches, scale, modifier)
		local observed, predicted, seenYards, totalYards = 0, 0, 0, 0
		for _, stretch in ipairs(stretches) do
			totalYards = totalYards + stretch.interval.yards
			if stretch.interval.speed then
				seenYards = seenYards + stretch.interval.yards
				observed = observed + stretch.interval.yards / (stretch.interval.speed * scale)
				-- both at sim file speeds, before the share of a path flown on from
				predicted = predicted + (stretch.step and stretch.step.distance / stretch.step.speed * stretch.share * (modifier or 1) or 0)
			end
		end
		return observed, predicted, seenYards, totalYards
	end

	-- one flight a few seconds off can be anything; two alike at the same speeds is the path
	---@param m SuggestMap
	---@return table<number, boolean> confirmed
	---@return table<number, boolean> onMap Paths the flights of this taxi map flew.
	---@return table<number, number> counts Flights that saw enough of each path.
	local function confirmPaths(m)
		local lib = m.lib
		local confirmed = {} ---@type table<number, boolean>
		local onMap = {} ---@type table<number, boolean>
		local counts = {} ---@type table<number, number>
		local seenOn = {} ---@type table<number, { gain: number, spread: table<number, number>, skip: number? }[]>
		for _, flight in ipairs(m.tried) do
			local without = lib.GetFlightInfoFromGeometry(flight.geometry, m.map, flight.analysis.record.speedModifier)
			if without then
				local byPath = stretchesByPath(lib, flight.intervals, without)
				for path, flown in pairs(flight.analysis:observe()) do
					local stretches = byPath[path]
					if stretches then
						onMap[path] = true
						local observed, predicted, seenYards, totalYards = totals(stretches, m.scale, flight.analysis.record.speedModifier)
						if totalYards == 0 or seenYards >= totalYards * PATH_MIN_SEEN then
							seenOn[path] = seenOn[path] or {}
							table.insert(seenOn[path], {
								gain = (predicted - observed) * (seenYards > 0 and totalYards / seenYards or 1),
								spread = spreadSpeeds(flown.speeds, flown.first, flown.last),
								skip = flown.last < #flight.analysis.data.pathPoints[path] - 1 and flown.last or nil,
							})
						end
					end
				end
			end
		end
		for path, list in pairs(seenOn) do
			counts[path] = #list
			local agree = #list >= 2
			for i = 1, #list do
				if abs(list[i].gain) < PATH_CONFIRMED_SECONDS or (list[i].gain > 0) ~= (list[1].gain > 0) or not agreeSpread(list[1].spread, list[i].spread, list[1].skip, list[i].skip) then
					agree = false
				end
			end
			confirmed[path] = agree
		end
		return confirmed, onMap, counts
	end

	-- the order the paths were flown in
	---@param intervals FlownStretch[]
	---@return { path: number }[] runs
	---@return table<number, number> runOf The first run of each path.
	local function runsOf(intervals)
		local runs, runOf = {}, {}
		for _, interval in ipairs(intervals) do
			local run = runs[#runs]
			if not run or run.path ~= interval.path then
				run = { path = interval.path }
				runs[#runs + 1] = run
				runOf[interval.path] = runOf[interval.path] or #runs
			end
		end
		return runs, runOf
	end

	-- in the order something was first suggested
	---@param state SuggestPaths
	---@param path number
	local function addToOrder(state, path)
		for _, known in ipairs(state.order) do
			if known == path then
				return
			end
		end
		state.order[#state.order + 1] = path
	end

	-- replaces the line an earlier flight gave the path
	---@param state SuggestPaths
	---@param path number
	---@param speeds table<number, number>|false `false` removes the speeds.
	---@param line string
	local function setLine(state, path, speeds, line)
		addToOrder(state, path)
		state.new[path] = speeds
		state.lines[path] = line
	end

	-- the same for its ramp line
	---@param state SuggestPaths
	---@param path number
	---@param ramp TaxiTimerLib-1.0_PathRamp|false `false` removes the ramps.
	---@param line string
	local function setRampLine(state, path, ramp, line)
		addToOrder(state, path)
		state.newRamps[path] = ramp
		state.rampLines[path] = line
	end

	---@param a number[]
	---@param b number[]
	---@return boolean
	local function sameList(a, b)
		if #a ~= #b then
			return false
		end
		for i = 1, #a do
			if a[i] ~= b[i] then
				return false
			end
		end
		return true
	end

	-- The ramp to write: the speeds flown, `{}` for none flown where the taxi map has a ramp, nil where it has none.
	---@param flown number[]
	---@param ofMap? number[] The ramp of the taxi map.
	---@return number[]?
	local function rampFor(flown, ofMap)
		if #flown > 0 or (ofMap and #ofMap > 0) then
			return flown
		end
	end

	-- nil is not the same as an empty list
	---@param a? number[]
	---@param b? number[]
	---@return boolean
	local function sameRamp(a, b)
		return (a == nil) == (b == nil) and sameList(a or {}, b or {})
	end

	-- only the points where the speed changes, starting from the taxi map speed
	---@param spread table<number, number>
	---@param first number
	---@param last number
	---@param cruise number
	---@return table<number, number> set
	local function collapseSpeeds(spread, first, last, cruise)
		local set, current = {}, cruise
		for point = first, last do
			local speed = spread[point]
			if speed and speed ~= current then
				set[point] = speed
				current = speed
			end
		end
		return set
	end

	---What a flight flew of a path split into taking off, landing and the path itself.
	---@class SuggestSplit
	---@field takeoff number[] Speeds of the first points, until the path speed is reached.
	---@field landing number[] Speeds of the last points, after the path speed was last flown.
	---@field takeoffDone boolean If the path speed was reached: the takeoff is whole.
	---@field landingDone boolean If the path speed was flown before the landing.
	---@field from number First point flown.
	---@field first number First point after taking off.
	---@field last number Last point before landing.
	---@field set table<number, number> Speeds the path sets, by point; a takeoff counts as the speed it took off to (a flight passing through flies that from the start).

	-- the speed most points were flown at, the faster on a tie
	---@param spread table<number, number>
	---@param first number
	---@param last number
	---@return number? speed
	local function mostFlown(spread, first, last)
		local points, most = {}, nil ---@type table<number, number>, number?
		for point = first, last do
			local speed = spread[point]
			if speed then
				points[speed] = (points[speed] or 0) + 1
				if not most or points[speed] > points[most] or (points[speed] == points[most] and speed > most) then
					most = speed
				end
			end
		end
		return most
	end

	-- A ramp runs from the start or to the end of the flight until the path speed, only if it took off or landed here.
	-- The path speed is what most points are flown at, capped at the taxi map speed: a slow path ramps to its own.
	---@param spread table<number, number> Speed flown from each point.
	---@param first number First point flown.
	---@param last number Last point flown.
	---@param count number Points of the path.
	---@param cruise number
	---@param takesOff boolean The flight began on the path.
	---@param lands boolean The flight ended on the path.
	---@param mostTakeoff? number Most points of takeoff, slow ones after them are of the path.
	---@param mostLanding? number The same for landing.
	---@return SuggestSplit
	local function splitRamps(spread, first, last, count, cruise, takesOff, lands, mostTakeoff, mostLanding)
		local split = { takeoff = {}, landing = {}, takeoffDone = false, landingDone = false, from = first, first = first, last = last, set = {} } ---@type SuggestSplit
		local level = min(cruise, mostFlown(spread, first, min(last, count - 1)) or cruise)
		if takesOff then
			for point = first, last do
				local speed = spread[point]
				if not speed then
					break
				elseif speed >= level or #split.takeoff == mostTakeoff then
					split.takeoffDone = true
					break
				end
				split.takeoff[#split.takeoff + 1] = speed
				split.first = point + 1
			end
		end
		if not split.takeoffDone or #split.takeoff > RAMP_MAX_POINTS then
			split.takeoff, split.first, split.takeoffDone = {}, first, false
		end
		if lands then
			-- the last point sets no speed
			for point = min(last, count - 1), split.first, -1 do
				local speed = spread[point]
				if not speed then
					break
				elseif speed >= level or #split.landing == mostLanding then
					split.landingDone = true
					break
				end
				table.insert(split.landing, 1, speed)
				split.last = point - 1
			end
		end
		if not split.landingDone or #split.landing > RAMP_MAX_POINTS then
			split.landing, split.last, split.landingDone = {}, last, false
		end
		local ofPath = {} ---@type table<number, number>
		for point = first, split.last do
			ofPath[point] = spread[max(point, split.first)]
		end
		split.set = collapseSpeeds(ofPath, first, split.last, cruise)
		return split
	end

	---@param spread table<number, number>
	---@return table<number, boolean> distinct
	---@return number count
	local function distinctSpeeds(spread)
		local distinct, count = {}, 0
		for _, speed in pairs(spread) do
			if not distinct[speed] then
				distinct[speed] = true
				count = count + 1
			end
		end
		return distinct, count
	end

	---What one flight shows of a path.
	---@class SuggestPathFlight
	---@field a FlightAnalysis
	---@field path number
	---@field flown PathObservation
	---@field count number Points of the path.
	---@field name string
	---@field whole boolean The flight flew all of the path.
	---@field had? table<number, number> Sim file speeds where it was flown.
	---@field text string How it compares to the taxi map speeds.
	---@field takesOff boolean The flight began on the path.
	---@field lands boolean The flight ended on the path.
	---@field split? SuggestSplit Its ramps and path speeds, if it took off or landed on it.
	---@field ramp? TaxiTimerLib-1.0_PathRamp What the sim file has.

	-- the ramp line from one flight, merged with what other flights gave
	---@param state SuggestPaths
	---@param f SuggestPathFlight
	---@param split SuggestSplit
	---@param text string
	local function suggestRamps(state, f, split, text)
		local path = f.path
		local ramp = state.newRamps[path]
		if not ramp then
			ramp = { takeoff = f.ramp and f.ramp.takeoff, landing = f.ramp and f.ramp.landing }
		end
		---@cast ramp TaxiTimerLib-1.0_PathRamp
		local merged = { takeoff = ramp.takeoff, landing = ramp.landing } ---@type TaxiTimerLib-1.0_PathRamp
		local ofMap = common.rampOf(f.a)
		-- a speed the path sets replaces the taxi map ramp, so no empty list is needed
		if f.takesOff and split.takeoffDone then
			merged.takeoff = rampFor(split.takeoff, not split.set[split.from] and ofMap and ofMap.takeoff or nil)
		end
		if f.lands and split.landingDone then
			merged.landing = rampFor(split.landing, not next(split.set) and ofMap and ofMap.landing or nil)
		end
		if not state.rampLines[path] and sameRamp(merged.takeoff, f.ramp and f.ramp.takeoff) and sameRamp(merged.landing, f.ramp and f.ramp.landing) then
			return -- the sim file has them
		end
		local parts = {}
		if merged.takeoff then
			parts[#parts + 1] = format("takeoff = { %s }", concat(merged.takeoff, ", "))
		end
		if merged.landing then
			parts[#parts + 1] = format("landing = { %s }", concat(merged.landing, ", "))
		end
		local thin = common.thinNote(state.support[path] or 0)
		if #parts > 0 then
			setRampLine(state, path, merged, format("    %s PATH_RAMPS:    [%d] = { %s }, -- %s (flight %d, %s%s)", f.ramp and "change in" or "add to", path, concat(parts, ", "), f.name, f.a.index, text, thin))
		elseif f.ramp then
			setRampLine(state, path, false, format("    remove from PATH_RAMPS:    [%d] = ... -- %s (flight %d, it was not flown at other speeds when taking off and landing%s)", path, f.name, f.a.index, thin))
		end
	end

	---@param m SuggestMap
	---@param state SuggestPaths
	---@param f SuggestPathFlight
	---@param confirmed table<number, boolean>
	---@param uniform boolean
	---@param distinct table<number, boolean>
	local function suggestSpeeds(m, state, f, confirmed, uniform, distinct)
		local a, path, flown, count, text = f.a, f.path, f.flown, f.count, f.text
		local parts = {}
		local newSpeeds = {} ---@type table<number, number>
		if uniform then
			parts[1] = format("[1] = %s", next(distinct))
			newSpeeds[1] = next(distinct)
			text = text .. format(", points %d to %d of %d were flown, all at one speed", flown.first, flown.last, count)
		else
			-- ramps are not speeds of the path: only flown where the flight begins and ends
			local split = f.split
			local ramps = split ~= nil
			local speeds = ramps and split and split.set or flown.speeds
			for _, point in ipairs(util.keys(speeds)) do
				if point ~= count then
					parts[#parts + 1] = format("[%d] = %s", point, speeds[point])
					newSpeeds[point] = speeds[point]
				end
			end
			if ramps and split then
				suggestRamps(state, f, split, text)
			end
			if not f.whole then
				text = text .. format(", points %d to %d of %d were flown", flown.first, flown.last, count)
			end
		end
		if #parts == 0 then
			-- the path sets nothing: its sim file speed is carried on from the path before, or is a ramp
			if f.had and m.sim.paths[path] then
				setLine(state, path, false, format("    remove from PATH_SPEEDS:    [%d] = ... -- %s (flight %d, %s%s)", path, f.name, a.index, state.rampLines[path] and "the speeds are those of taking off and landing" or "the speed is carried on from the path before it", common.thinNote(state.support[path] or 0)))
			end
			return
		end
		local unsure = {}
		-- the point of a change is unsure on one flight, sure where two or more agree
		if not confirmed[path] then
			for i, point in ipairs(flown.unsure) do
				unsure[i] = tostring(point)
			end
		end
		setLine(state, path, newSpeeds, format("    %s PATH_SPEEDS:    [%d] = { %s }, -- %s (flight %d, %s%s%s)", f.had and "change in" or "add to", path, concat(parts, ", "), f.name, a.index, text, #unsure > 0 and (", not sure about point " .. concat(unsure, ", ")) or "", common.thinNote(state.support[path] or 0)))
	end

	-- if the sim file already has the ramps and path speeds a flight flew
	---@param m SuggestMap
	---@param path number
	---@param split SuggestSplit
	---@param takesOff boolean
	---@param lands boolean
	---@param baseline number
	---@return boolean
	local function sameRamps(m, path, split, takesOff, lands, baseline)
		local ramp = m.sim.pathRamps[path]
		local ofMap = common.rampOfMap(m)
		-- a speed the path sets replaces the taxi map ramp, so no empty list then
		if takesOff and split.takeoffDone and not sameRamp(ramp and ramp.takeoff, rampFor(split.takeoff, not split.set[split.from] and ofMap and ofMap.takeoff or nil)) then
			return false
		end
		if lands and split.landingDone and not sameRamp(ramp and ramp.landing, rampFor(split.landing, not next(split.set) and ofMap and ofMap.landing or nil)) then
			return false
		end
		local speeds = m.sim.paths[path]
		local had = speeds and collapseSpeeds(spreadSpeeds(speeds, split.from, split.last, baseline), split.from, split.last, baseline) or {}
		return sameSpread(had, split.set)
	end

	-- what one flight says a path needs: speeds of its own, or to lose the ones it has
	---@param m SuggestMap
	---@param state SuggestPaths
	---@param a FlightAnalysis
	---@param path number
	---@param flown PathObservation
	---@param stretches SuggestStretches
	---@param runs { path: number }[]
	---@param runOf table<number, number>
	---@param confirmed table<number, boolean>
	---@param baseline number The speed of the path without an entry.
	local function suggestPath(m, state, a, path, flown, stretches, runs, runOf, confirmed, baseline)
		local observed, predicted, seenYards, totalYards = totals(stretches, m.scale, a.record.speedModifier)
		local seen = totalYards == 0 or seenYards >= totalYards * PATH_MIN_SEEN
		if not seen then
			if abs(predicted - observed) * totalYards / max(seenYards, 1) >= PATH_LEAST_SECONDS and not state.lines[path] and not state.notes[path] then
				state.notes[path] = format("    path %d (%s) looks %.0f sec %s than the speeds of the taxi map give, but only %.0f%% of it was seen in flight %d. Fly it again to see all of it", path, a.data.pathName(path) or "?", abs(predicted - observed) * totalYards / max(seenYards, 1), predicted > observed and "shorter" or "longer", seenYards / totalYards * 100, a.index)
			end
			return
		end
		local gain = (predicted - observed) * (seenYards > 0 and totalYards / seenYards or 1)
		local count = #a.data.pathPoints[path]
		-- the last point sets no speed: flown up to the one before is flown whole
		-- a path at a pass-through taxi node can only be flown across: that is all there is to see of it
		local pathEnds = a.data.pathEnds[path]
		local startsAtTransit = pathEnds ~= nil and m.transit[pathEnds.from] ~= nil
		local endsAtTransit = pathEnds ~= nil and m.transit[pathEnds.to] ~= nil
		local whole = (flown.first == 1 or (startsAtTransit and flown.first <= TRANSIT_SKIP_POINTS + 1))
			and (flown.last >= count - 1 or (endsAtTransit and flown.last >= count - 1 - TRANSIT_SKIP_POINTS))
		local name = a.data.pathName(path) or "?"
		local runIndex = runOf[path] or 1
		local had = m.sim.paths[path] and spreadSpeeds(m.sim.paths[path], flown.first, flown.last) or nil
		local spread = spreadSpeeds(flown.speeds, flown.first, flown.last)
		if had then
			had[count] = nil -- the last point sets no speed
		end
		spread[count] = nil
		-- ramps are of where the flight began and ended: a flight passing the path does not slow on it
		local takesOff = runIndex == 1 and flown.first == 1
		local lands = runs[#runs] ~= nil and runs[#runs].path == path and flown.last >= count - 1
		local ramp = m.sim.pathRamps[path]
		local split ---@type SuggestSplit?
		if (takesOff or lands) and whole then
			split = splitRamps(spread, flown.first, flown.last, count, baseline, takesOff, lands)
		end
		if whole and takesOff and lands then
			state.ends[path] = { flight = a, spread = spread, cruise = baseline, first = flown.first, last = flown.last, count = count }
		end
		-- also where it flew the taxi map speed from the start or to the end and the taxi map has a ramp
		local ofMap = common.rampOfMap(m)
		local rampsMatter = split ~= nil and (ramp ~= nil
			or (split.takeoffDone and rampFor(split.takeoff, ofMap and ofMap.takeoff) ~= nil)
			or (split.landingDone and rampFor(split.landing, ofMap and ofMap.landing) ~= nil))
		local text = format("%.0f sec %s than the speeds of the taxi map give", abs(gain), gain > 0 and "shorter" or "longer")
		-- one speed all the way needs not every point seen: the game skips the points next to a node we passed
		local distinct, numDistinct = distinctSpeeds(spread)
		local uniform = not whole and numDistinct == 1 and (flown.last - flown.first + 1) >= count * PATH_MIN_SEEN
		-- with sim file speeds also when it nets out: a fast stretch can make up for slow ends
		if abs(gain) < PATH_LEAST_SECONDS and not (had and whole) then
			if whole and takesOff and lands then
				state.alone[path] = { a = a, path = path, flown = flown, count = count, name = name, whole = true, text = text, takesOff = true, lands = true, split = split, ramp = ramp }
			end
		elseif not (rampsMatter and split and sameRamps(m, path, split, takesOff, lands, baseline) or not rampsMatter and sameSpread(had, spread)) then
			if whole or uniform then
				---@type SuggestPathFlight
				local f = { a = a, path = path, flown = flown, count = count, name = name, whole = whole, had = had, text = text, takesOff = takesOff, lands = lands, split = rampsMatter and split or nil, ramp = ramp }
				suggestSpeeds(m, state, f, confirmed, uniform, distinct)
			elseif not state.lines[path] then
				state.inPart[path] = true
				-- a ramp is seen whole by a flight that began or ended here, also if it did not fly the rest
				local ends = (takesOff or lands) and splitRamps(spread, flown.first, flown.last, count, baseline, takesOff, lands) or nil
				if ends and (#ends.takeoff > 0 or #ends.landing > 0) then
					---@type SuggestPathFlight
					local f = { a = a, path = path, flown = flown, count = count, name = name, whole = false, had = had, text = text, takesOff = takesOff, lands = lands, ramp = ramp }
					if next(ends.set) then
						-- the speeds between them are of the path, also where the rest was not flown
						f.split = ends
						suggestSpeeds(m, state, f, confirmed, false, distinct)
					else
						suggestRamps(state, f, ends, format("%s, points %d to %d of %d were flown", text, flown.first, flown.last, count))
					end
					-- it is off by the ramp that was seen: no flight to ask for
					return
				end
				state.passed[path] = state.passed[path] or (not had and a or nil)
				state.notes[path] = format("    path %d (%s) is %s%s, but flight %d only flew points %d to %d of %d. %s", path, name, text, had and " and differs from the sim file" or "", a.index, flown.first, flown.last, count,
					(startsAtTransit or endsAtTransit) and "It starts or ends at a taxi node that flights only pass through, so only a flight across it can tell" or FLY_ALONE)
			end
		end
	end

	---@param m SuggestMap
	---@param state SuggestPaths
	---@param flight SuggestFlight
	---@param confirmed table<number, boolean>
	local function suggestFlight(m, state, flight, confirmed)
		local a = flight.analysis
		local without = m.lib.GetFlightInfoFromGeometry(flight.geometry, m.map, a.record.speedModifier)
		local flown = a:observe()
		if not without then
			return
		end
		local byPath = stretchesByPath(m.lib, flight.intervals, without)
		local runs, runOf = runsOf(flight.intervals)
		-- the speed a path has without an entry: of the taxi map its points go by
		local baselines = {} ---@type table<number, number>
		for i, point in ipairs(flight.geometry.points) do
			if not baselines[point.pathId] then
				local area = m.lib.GetPointArea(flight.geometry, i, m.map)
				baselines[point.pathId] = a:roundSpeed(area == m.map and without.areaSpeed or m.lib.Speed(area) * without.speedModifier)
			end
		end
		for _, path in ipairs(util.keys(flown)) do
			local stretches = byPath[path]
			if stretches then
				suggestPath(m, state, a, path, flown[path], stretches, runs, runOf, confirmed, baselines[path] or a:roundSpeed(without.areaSpeed))
			end
		end
	end

	---@param m SuggestMap
	---@param path number
	---@return SuggestFlight[]
	local function flightsOn(m, path)
		if not m.onPath then
			m.onPath = {}
			for _, flight in ipairs(m.tried) do
				local seen = {} ---@type table<number, boolean>
				for _, point in ipairs(flight.geometry.points) do
					if not seen[point.pathId] then
						seen[point.pathId] = true
						m.onPath[point.pathId] = m.onPath[point.pathId] or {}
						table.insert(m.onPath[point.pathId], flight)
					end
				end
			end
		end
		return m.onPath[path] or {}
	end

	-- Seconds the flights are off by on the path alone: the rest of a route says nothing of it.
	-- A flight not seen on enough of it goes by what is left of the flight.
	---@param m SuggestMap
	---@param path number
	---@return number seconds
	local function offOnPath(m, path)
		local seconds = 0
		for _, flight in ipairs(flightsOn(m, path)) do
			local legs, rest = flight.analysis:legs()
			local off = abs(rest or 0)
			for _, leg in ipairs(legs or {}) do
				if leg.path == path and leg.seen > 0 then
					off = abs(leg.seen - leg.sim)
				end
			end
			seconds = seconds + off
		end
		return seconds
	end

	-- Slow ends are ramps if only flights that begin or end there fly them, path speeds if passing flights do too.
	-- One flight can not tell: each end is tried both ways, the best for all flights on the path is written.
	---@param m SuggestMap
	---@param state SuggestPaths
	---@param path number
	local function shapeEnds(m, state, path)
		local ends = state.ends[path]
		local known = state.lines[path] or state.rampLines[path]
		-- with no line the lone flight flew what the sim file has, and a flight of a part is off
		-- speeds taken out for ramps are slow ends too
		local removed = state.new[path] == false and not state.newRamps[path] or state.newRamps[path] == false
		if not ends or not (known or state.inPart[path]) or removed then
			return
		end
		local lib = m.lib
		local ofMap = common.rampOfMap(m)
		---@param speeds? table<number, number>
		---@param ramp? TaxiTimerLib-1.0_PathRamp
		---@return number seconds
		local function off(speeds, ramp)
			local restoreSpeeds = override(lib.Sim, "PATH_SPEEDS", path, speeds)
			local restoreRamp = override(lib.Sim, "PATH_RAMPS", path, ramp)
			local seconds = offOnPath(m, path)
			restoreRamp()
			restoreSpeeds()
			return seconds
		end
		local best = (known and off(state.new[path] or nil, state.newRamps[path] or nil) or offOnPath(m, path)) - SHAPE_MIN_SECONDS
		local bestSpeeds ---@type table<number, number>?
		local bestRamp ---@type TaxiTimerLib-1.0_PathRamp?
		local found = false
		-- an end can be a ramp for its outer points only and of the path for the rest
		local all = splitRamps(ends.spread, ends.first, ends.last, ends.count, ends.cruise, true, true)
		for shape = 0, (#all.takeoff + 1) * (#all.landing + 1) - 1 do
			local mostTakeoff, mostLanding = #all.takeoff - shape % (#all.takeoff + 1), #all.landing - floor(shape / (#all.takeoff + 1))
			local asTakeoff, asLanding = mostTakeoff > 0, mostLanding > 0
			local split = splitRamps(ends.spread, ends.first, ends.last, ends.count, ends.cruise, asTakeoff, asLanding, mostTakeoff, mostLanding)
			if (not asTakeoff or split.takeoffDone) and (not asLanding or split.landingDone) and (#split.takeoff > 0 or #split.landing > 0) then
				local speeds = split.set
				---@type TaxiTimerLib-1.0_PathRamp
				local ramp = {
					takeoff = asTakeoff and rampFor(split.takeoff, not speeds[split.from] and ofMap and ofMap.takeoff or nil) or nil,
					landing = asLanding and rampFor(split.landing, not next(speeds) and ofMap and ofMap.landing or nil) or nil,
				}
				local seconds = off(next(speeds) and speeds or nil, (ramp.takeoff or ramp.landing) and ramp or nil)
				if seconds < best then
					best, bestSpeeds, bestRamp, found = seconds, speeds, ramp, true
				end
			end
		end
		if not found or not bestSpeeds or not bestRamp then
			return
		end
		local comment = known and known:match(" %-%- (.*)$")
			or format("%s (flight %d, its slow ends the way that brings the flights that flew a part of it closer)", ends.flight.data.pathName(path) or "?", ends.flight.index)
		state.lines[path], state.new[path], state.rampLines[path], state.newRamps[path] = nil, nil, nil, nil
		if next(bestSpeeds) then
			local parts = {} ---@type string[]
			for _, point in ipairs(util.keys(bestSpeeds)) do
				parts[#parts + 1] = format("[%d] = %s", point, bestSpeeds[point])
			end
			setLine(state, path, bestSpeeds, format("    %s PATH_SPEEDS:    [%d] = { %s }, -- %s", m.sim.paths[path] and "change in" or "add to", path, concat(parts, ", "), comment))
		end
		if bestRamp.takeoff or bestRamp.landing then
			local parts = {} ---@type string[]
			if bestRamp.takeoff then
				parts[#parts + 1] = format("takeoff = { %s }", concat(bestRamp.takeoff, ", "))
			end
			if bestRamp.landing then
				parts[#parts + 1] = format("landing = { %s }", concat(bestRamp.landing, ", "))
			end
			setRampLine(state, path, bestRamp, format("    %s PATH_RAMPS:    [%d] = { %s }, -- %s", m.sim.pathRamps[path] and "change in" or "add to", path, concat(parts, ", "), comment))
		end
	end

	-- a line must bring all flights on the path closer, not only the one it was seen on
	---@param m SuggestMap
	---@param state SuggestPaths
	---@param onMap table<number, boolean>
	local function keepTheOnesThatHelp(m, state, onMap)
		local lib = m.lib
		for _, path in ipairs(state.order) do
			if onMap[path] then
				shapeEnds(m, state, path)
			end
			local new, newRamp = state.new[path], state.newRamps[path]
			-- only the flights of this taxi map judge it; `was` is kept, earlier taxi maps are already in the simulation
			state.was[path] = state.was[path] or { speeds = m.sim.paths[path], ramp = m.sim.pathRamps[path] }
			local was = state.was[path]
			local sameSpeeds = new == nil or (new ~= false and sameSpread(new, was.speeds))
			local rampsSame = newRamp == nil or (newRamp ~= false and was.ramp ~= nil and sameRamp(newRamp.takeoff, was.ramp.takeoff) and sameRamp(newRamp.landing, was.ramp.landing))
			if (new ~= nil or newRamp ~= nil) and sameSpeeds and rampsSame then
				-- the flights came to what the sim file has
				state.lines[path], state.rampLines[path] = nil, nil
			elseif (new ~= nil or newRamp ~= nil) and (state.lines[path] or state.rampLines[path]) and onMap[path] then
				---@return number before
				---@return number after
				local function tryIt()
					local off = offOnPath(m, path)
					local restores = {} ---@type (fun())[]
					if new ~= nil then
						restores[#restores + 1] = override(lib.Sim, "PATH_SPEEDS", path, new or nil)
					end
					if newRamp ~= nil then
						restores[#restores + 1] = override(lib.Sim, "PATH_RAMPS", path, newRamp or nil)
					end
					local with = offOnPath(m, path)
					for i = #restores, 1, -1 do
						restores[i]()
					end
					return off, with
				end
				local before, after = tryIt()
				local ends = flightsOn(m, path)[1].analysis.data.pathEnds[path]
				if before - after < PATH_MIN_NET_SECONDS and ends and state.flownAtEnds then
					-- a corner at its ends flown otherwise can make up for it: retried with the ends as flown
					local restore = state.flownAtEnds(ends.from, ends.to)
					before, after = tryIt()
					restore()
				end
				-- sim file path speeds that were flown as ramps are moved, also if the flights fit the same
				local moved = was.speeds ~= nil and was.ramp == nil and new and newRamp and after <= before + 0.05
				if before - after < PATH_MIN_NET_SECONDS and not moved then
					-- a ramp line that changes nothing only says what the sim file has another way
					if newRamp == nil or after > before + 0.05 then
						state.notes[path] = format("    path %d (%s) would not bring what the flights flew of it any closer (%.1f sec off now, %.1f sec off with it), so the flights on it disagree or it needs other speeds, and it is left alone", path, (m.tried[1] and m.tried[1].analysis.data.pathName(path)) or "?", before, after)
					end
					state.lines[path], state.rampLines[path] = nil, nil
				end
				-- what is written stays in place: the next paths are judged with it
				if new ~= nil and common.isWritten(state.lines[path]) then
					m.restores[#m.restores + 1] = override(lib.Sim, "PATH_SPEEDS", path, new or nil)
				end
				if newRamp ~= nil and common.isWritten(state.rampLines[path]) then
					m.restores[#m.restores + 1] = override(lib.Sim, "PATH_RAMPS", path, newRamp or nil)
				end
			end
		end
	end

	-- the paths off by more than a few seconds with the taxi map speeds
	---@param m SuggestMap
	---@param state SuggestPaths
	function paths.suggest(m, state)
		local lib = m.lib
		local savedPaths, savedRamps = lib.Sim.PATH_SPEEDS, lib.Sim.PATH_RAMPS
		lib.Sim.PATH_SPEEDS, lib.Sim.PATH_RAMPS = {}, {}
		local confirmed, onMap, counts = confirmPaths(m)
		state.support = counts
		for _, flight in ipairs(m.tried) do
			suggestFlight(m, state, flight, confirmed)
		end
		-- close flown alone but off when passed through: the lone flight is tried, its slow ends as ramps
		for _, path in ipairs(util.keys(state.passed)) do
			local f = state.alone[path] ---@type SuggestPathFlight?
			-- a ramp line from a flight of one end gives way: the lone flight flew all of it
			if f and not state.lines[path] then
				state.rampLines[path], state.newRamps[path] = nil, nil
				f.text = format("%s, but flight %d that passed through it is further off", f.text, state.passed[path].index)
				suggestSpeeds(m, state, f, confirmed, false, {})
			end
		end
		state.alone, state.passed = {}, {}
		lib.Sim.PATH_SPEEDS, lib.Sim.PATH_RAMPS = savedPaths, savedRamps
		for _, path in ipairs(util.keys(state.inPart)) do
			if onMap[path] and not state.lines[path] and not state.rampLines[path] then
				shapeEnds(m, state, path)
			end
		end
		state.inPart = {}
		keepTheOnesThatHelp(m, state, onMap)
	end

	-- Prints the suggested paths and the notes on the others.
	---@param state SuggestPaths
	---@param suggestions string[] The suggested lines are added.
	---@return boolean printed
	---@return string[] notes Notes on the paths not suggested.
	function paths.print(state, suggestions)
		local noteLines = {}
		table.sort(state.order)
		local lines = {}
		for _, path in ipairs(state.order) do
			lines[#lines + 1] = state.lines[path]
			lines[#lines + 1] = state.rampLines[path]
		end
		for _, path in ipairs(util.keys(state.notes)) do
			if not state.lines[path] and not state.rampLines[path] then
				-- flown on its own already: why the passing flight differs is for the analysis to tell
				local note = state.notes[path]
				local at = state.ends[path] and note:find(FLY_ALONE, 1, true)
				noteLines[#noteLines + 1] = at and note:sub(1, at - 1) .. FLOWN_ALONE or note
			end
		end
		local printed = #lines > 0 or #noteLines > 0
		if printed then
			print("\n  paths with their own speeds")
			for _, line in ipairs(lines) do
				print(line)
				suggestions[#suggestions + 1] = line
			end
			for _, line in ipairs(noteLines) do
				print(line)
			end
		end
		return printed, noteLines
	end

	return paths
end
