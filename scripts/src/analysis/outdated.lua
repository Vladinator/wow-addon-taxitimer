-- Finds the taxi nodes the taxi data is of another build of the game for: the flights take off or land somewhere else than the data has their paths begin and end.
-- No change to the simulation makes up for that, the csv files of the game have to be the ones of the build that is played.

local AWAY_YARDS = 60 -- yards from the first or last point of a flight it was first or last seen, for it to be somewhere else (a flight is seen within 20 yards of them, and up to 60 where the last samples are missing)
local MIN_FLIGHTS = 2 -- flights that took off or landed at the taxi node, which all have to say so

---@param ctx AnalysisContext
---@return fun(analyses: FlightAnalysis[]): TodoItem[]
return function(ctx)
	local util = ctx.util
	local format, concat = string.format, table.concat

	---What the flights that took off or landed at a taxi node say.
	---@class OutdatedNode
	---@field flights number[] The flights that were somewhere else.
	---@field near number How many were where the data has it.
	---@field least number The yards the closest of the ones that were somewhere else was.
	---@field most number And the furthest.

	-- The taxi nodes of one game the data is out of date for, as what is left to do about them.
	---@param analyses FlightAnalysis[] The flights of one game.
	---@return TodoItem[]
	return function(analyses)
		local nodes = {} ---@type table<number, OutdatedNode>
		---@param a FlightAnalysis
		---@param node number
		---@param sample { x: number, y: number }
		---@param point? { x: number, y: number }
		local function seen(a, node, sample, point)
			if not point then
				return
			end
			nodes[node] = nodes[node] or { flights = {}, near = 0, least = math.huge, most = 0 }
			local of = nodes[node]
			local yards = math.sqrt((point.x - sample.x) ^ 2 + (point.y - sample.y) ^ 2)
			if yards >= AWAY_YARDS then
				of.flights[#of.flights + 1] = a.index
				of.least, of.most = math.min(of.least, yards), math.max(of.most, yards)
			else
				of.near = of.near + 1
			end
		end
		for _, a in ipairs(analyses) do
			local route, points = a.record.route, a.record.points
			-- a flight that was loading another map or landed where it was asked to is not seen where its route begins and ends
			if not a.incomplete and not a.noPosition and a.jumpTime == 0 and not a.record.early and route and points and #a.track >= 2 then
				seen(a, route[1], a.track[1], a.data.points[points[1]])
				seen(a, route[#route], a.track[#a.track], a.data.points[points[#points]])
			end
		end
		local items = {} ---@type TodoItem[]
		for _, node in ipairs(util.keys(nodes)) do
			local of = nodes[node]
			if #of.flights >= MIN_FLIGHTS and of.near == 0 then
				local data = analyses[1].data
				items[#items + 1] = {
					key = format("taxi node %d", node),
					why = format(
						"the %d flights that took off or landed at %s did so %.0f to %.0f yd from where its paths begin and end (flights %s), so the taxi data is of another build than the game: put the csv files of the build that is played in scripts/data/csv_%s and run launcher.lua",
						#of.flights, data.nodeName(node), of.least, of.most, concat(of.flights, ", "), data.client
					),
				}
			end
		end
		return items
	end
end
