-- The taxi nodes only ever passed through: between two taxi maps, not places to fly from or to.
-- A path that starts or ends at one can not be flown on its own, so it is not suggested to be flown.
-- To tell them from taxi nodes nobody started at yet, one needs a path to a same-named node on another taxi map.

local MIN_PASSES = 2 -- flights that must have passed a taxi node, none starting or ending there, for it to count

---The name of a taxi node without the name of where it is.
---@param name string
---@return string
local function baseName(name)
	return (name:match("^([^,]+)")) or name
end

---The taxi nodes flights only passed through, with how many passed them. All flights are of one game.
---@param analyses FlightAnalysis[]
---@return table<number, number> transit
return function(analyses)
	local passed = {} ---@type table<number, number>
	local ended = {} ---@type table<number, boolean>
	for _, a in ipairs(analyses) do
		local route = a:flownNodes()
		-- a flight asked to land early did not end at the last taxi node of its route
		if #route >= 2 and not a.record.early then
			ended[route[1]] = true
			ended[route[#route]] = true
			for k = 2, #route - 1 do
				passed[route[k]] = (passed[route[k]] or 0) + 1
			end
		end
	end
	local transit = {} ---@type table<number, number>
	if not analyses[1] then
		return transit
	end
	local data = analyses[1].data
	-- the game files say so for the tunnels between two layers of a map
	for id in pairs(data.nodes) do
		if data.lib.IsTransitNode(id) then
			transit[id] = passed[id] or 0
		end
	end
	-- and the flights for the ones the game files do not say it for
	for from, destinations in pairs(data.paths) do
		for to in pairs(destinations) do
			local a, b = data.nodes[from], data.nodes[to]
			-- the two ends of a path between taxi maps are taxi nodes with the same name on both
			if a and b and a.map ~= b.map and baseName(a.name) == baseName(b.name) then
				for _, node in ipairs({ from, to }) do
					local count = passed[node]
					if not transit[node] and count and count >= MIN_PASSES and not ended[node] then
						transit[node] = count
					end
				end
			end
		end
	end
	return transit
end
