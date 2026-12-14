-- Lists where the recorded flights went from one map to another, with what was seen there: how long the flight was held up (a loading
-- screen), how far it was moved, and what the taxi data and the library make of it. A change the library flies through that moved the
-- flights is one it has wrong, as is one the library jumps that the flights flew.

local HELD_SECONDS = 2 -- seconds between two samples for the flight to have been held up, they are half a second apart
local MOVED_YARDS = 60 -- yards between two samples for the flight to have been set down elsewhere, where that is also more than it flies in the time
local MOVED_TIMES = 3 -- how many times what it flies in the time that is

---What the flights saw going from one map to another.
---@class MapChange
---@field client string
---@field from number
---@field to number
---@field flights number[]
---@field held number[] The least and the most seconds between the samples either side of it.
---@field moved number[] The least and the most yards between them, seen from above.
---@field jumped boolean If a flight was set down further on than it could have flown.
---@field apart? number The yards between the points of the path either side of it, nothing where the paths do not change map there.
---@field level? number And seen from above.
---@field flies? boolean If the library flies from the one to the other.
---@field route string The route of the first flight that was seen there.

---@return fun(analyses: FlightAnalysis[]): string[]
return function()
	local format, sqrt, min, max = string.format, math.sqrt, math.min, math.max

	---@param analyses FlightAnalysis[]
	---@return string[] lines
	return function(analyses)
		local changes, order = {}, {} ---@type table<string, MapChange>, string[]
		for _, a in ipairs(analyses) do
			local track, points = a.track, a.record.points or {}
			for j = 2, a.noPosition and 0 or #track do
				local before, after = track[j - 1], track[j]
				-- a flight that landed is on the map of where it landed, which is not a change of map on the way
				if before.map ~= after.map and after.speed > 0 then
					local key = format("%s %d %d", a.data.client, before.map, after.map)
					local change = changes[key]
					if not change then
						change = { client = a.data.client, from = before.map, to = after.map, flights = {}, held = { math.huge, 0 }, moved = { math.huge, 0 }, jumped = false, route = a:routeName() }
						changes[key] = change
						order[#order + 1] = key
						for k = 2, #points do
							local first, second = a.data.points[points[k - 1]], a.data.points[points[k]]
							if first and second and first.map == before.map and second.map == after.map then
								change.level = sqrt((first.x - second.x) ^ 2 + (first.y - second.y) ^ 2)
								change.apart = sqrt(change.level ^ 2 + (first.z - second.z) ^ 2)
								change.flies = a.data.lib.FliesBetween(first, second)
							end
						end
					end
					local seconds, yards = after.t - before.t, sqrt((after.x - before.x) ^ 2 + (after.y - before.y) ^ 2)
					change.flights[#change.flights + 1] = a.index
					change.held = { min(change.held[1], seconds), max(change.held[2], seconds) }
					change.moved = { min(change.moved[1], yards), max(change.moved[2], yards) }
					change.jumped = change.jumped or yards > max(MOVED_YARDS, max(before.speed, after.speed) * seconds * MOVED_TIMES)
				end
			end
		end
		table.sort(order)
		local lines = {} ---@type string[]
		for _, key in ipairs(order) do
			local change = changes[key]
			local seen = format("%s the flights were %s and moved %.0f to %.0f yd",
				change.held[2] >= HELD_SECONDS and format("held up for %.1f to %.1f sec,", change.held[1], change.held[2]) or "not held up,",
				change.jumped and "set down elsewhere" or "flown on",
				change.moved[1], change.moved[2])
			local data ---@type string
			if not change.apart then
				data = "the paths do not change map there, it is a part of the same map"
			else
				data = format("the points of the path are %.0f yd apart there (%.0f seen from above) and the library %s", change.apart, change.level, change.flies and "flies from the one to the other" or "jumps")
			end
			-- flown through where the flights were set down elsewhere, or jumped where they flew on without being held up
			local wrong = (change.flies and change.jumped or change.flies == false and not change.jumped and change.held[2] < HELD_SECONDS) and "LOOK INTO: " or ""
			lines[#lines + 1] = format("  %s%s map %d > %d, %d flight%s: %s; %s (e.g. flight %d, %s)", wrong, change.client, change.from, change.to, #change.flights, #change.flights == 1 and "" or "s", seen, data, change.flights[1], change.route)
		end
		if #lines == 0 then
			lines[1] = "  no flight went from one map to another"
		end
		table.insert(lines, 1, "\nWhere the flights went from one map to another")
		return lines
	end
end
