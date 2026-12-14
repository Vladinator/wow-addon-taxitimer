-- Where the route divides at a taxi node a flight passed, going by a flight that landed there from the same one.
-- The routes part at a shallow angle, so a shorter distance than `--near` is used.

local format = string.format

local DIVERGE_NEAR = 8 -- yards from the track of the flight that landed that a flight is still on it

---What was found for a flight that passed a taxi node.
---@class AnalysisDivergenceFound
---@field lander FlightAnalysis The flight that landed at the taxi node.
---@field sample number Index of the last sample on the track of the one that landed.
---@field seconds number Seconds after the click of that sample.

---@alias AnalysisDivergenceFinder fun(passer: FlightAnalysis, from: number, node: number): AnalysisDivergenceFound?

---From the flights that asked for a stop at a taxi node flown past: the latest ask that still landed there,
---and the earliest that went on. The point of no return is between the two.
---@alias AnalysisStopWindow fun(from: number, node: number, to: number): number?, number?

---@class AnalysisStopPress
---@field flight FlightAnalysis
---@field node number The taxi node it was meant for.
---@field asked number Seconds after take off it was asked.
---@field notch number Seconds after take off the bar shows the taxi node: the last time it offers the stop.
---@field landed boolean If the flight landed at the taxi node.

-- the tracks of two flights do not change, and comparing them is most of the time of a run
local samples = setmetatable({}, { __mode = "k" }) ---@type table<FlightAnalysis, table<FlightAnalysis, number|false>>

---The end of the longest stretch of the passer on the lander's track: where the two routes divide.
---@param passer FlightAnalysis
---@param lander FlightAnalysis
---@return number? sample
local function divergenceSample(passer, lander)
	local known = samples[passer]
	if not known then
		known = {}
		samples[passer] = known
	end
	if known[lander] ~= nil then
		return known[lander] or nil
	end
	local track = passer.track
	local best, runStart ---@type number?, number?
	local bestLength = 0
	for i = 1, #track do
		local on = not (i > 1 and passer.steps[i].kind == "jump") and lander:distanceToTrack(track[i].x, track[i].y, track[i].map) <= DIVERGE_NEAR
		if on and not runStart then
			runStart = i
		end
		if runStart and (not on or i == #track) then
			local last = on and i or i - 1
			if last - runStart + 1 > bestLength then
				best, bestLength = last, last - runStart + 1
			end
			runStart = nil
		end
	end
	known[lander] = best or false
	return best
end

---The taxi node of the route the flight ended nearest to.
---@param a FlightAnalysis
---@param checkpoints TaxiTimerLib-1.0_FlightCheckpoint[]
---@param info TaxiTimerLib-1.0_FlightInfo
---@return number? index The place of the taxi node in the route.
local function landedAt(a, checkpoints, info)
	local last = a.track[#a.track]
	local best, bestYards = nil, math.max(a.far, 100)
	for k = 2, #checkpoints do
		local point = a:landingPoint(info, k)
		if point and a:sameMap(last.map, point.map) then
			local yards = math.sqrt((last.x - point.x) ^ 2 + (last.y - point.y) ^ 2)
			if yards < bestYards then
				best, bestYards = k, yards
			end
		end
	end
	return best
end

---@param analyses FlightAnalysis[]
---@return AnalysisDivergenceFinder
---@return AnalysisStopWindow
---@return AnalysisStopPress[]
return function(analyses)
	-- landers by the taxi node they came from and the one they landed at
	local landers = {} ---@type table<string, FlightAnalysis[]>
	for _, a in ipairs(analyses) do
		local route = a.record.route
		-- no time between samples across a loading screen, no track without positions
		if not a.incomplete and not a.noPosition and a.jumpTime == 0 and type(route) == "table" and #route >= 2 and #a.track >= 2 then
			local key = route[#route - 1] .. " " .. route[#route]
			landers[key] = landers[key] or {}
			table.insert(landers[key], a)
		end
	end

	-- the stops asked for, by the way past the taxi node they were meant for
	local landed, went = {}, {} ---@type table<string, number>, table<string, number>
	local presses = {} ---@type AnalysisStopPress[]
	for _, a in ipairs(analyses) do
		if a.record.early and not a.noPosition and a.jumpTime == 0 and #a.track >= 2 then
			local info = a:replay()
			local checkpoints = info and a.lib.GetFlightCheckpoints(info) or {}
			local ended = info and landedAt(a, checkpoints, info)
			if info and ended then
				local asked = a.record.early - a.start
				-- meant for the next taxi node when asked, going by when the flight lands at them
				-- no flight lands where it goes from one layer of the map to another
				for k = 2, #checkpoints - 1 do
					if checkpoints[k].landTime > asked and not checkpoints[k].transit then
						local key = format("%d %d %d", checkpoints[k].nodeID, checkpoints[k - 1].nodeID, checkpoints[k + 1].nodeID)
						if ended == k then
							landed[key] = math.max(landed[key] or -math.huge, asked)
						elseif ended > k then
							went[key] = math.min(went[key] or math.huge, asked)
						end
						if ended >= k then
							presses[#presses + 1] = { flight = a, node = checkpoints[k].nodeID, asked = asked, notch = checkpoints[k].time, landed = ended == k }
						end
						break
					end
				end
			end
		end
	end

	local function window(from, node, to)
		local key = format("%d %d %d", node, from, to)
		return landed[key], went[key]
	end

	local function find(passer, from, node)
		if passer.noPosition or passer.jumpTime ~= 0 or #passer.track < 2 then
			return nil
		end
		local best ---@type AnalysisDivergenceFound?
		for _, lander in ipairs(landers[from .. " " .. node] or {}) do
			if lander ~= passer then
				local sample = divergenceSample(passer, lander)
				-- the one that was followed the longest tells the most
				if sample and (not best or sample > best.sample) then
					best = { lander = lander, sample = sample, seconds = passer.track[sample].t }
				end
			end
		end
		return best
	end

	return find, window, presses
end
