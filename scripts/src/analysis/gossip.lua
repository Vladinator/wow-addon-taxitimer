-- What the gossip options that put the player on a flight can be: the flights between the taxi nodes close to where the flight started and ended that take as long as it did.

local START_YARDS = 200 -- how far from a taxi node the player can be when the flight starts (it is seen up to a moment after taking off)
local END_YARDS = 300 -- how far from a taxi node the player can be when the flight is over (the player is seen some seconds after landing)
local MAX_SHOWN = 4 -- the candidates shown for each
local CLOSE_SECONDS = 3 -- a candidate that is this close in time is a good one
local APART_SECONDS = 3 -- and the next one has to be this much further off for the first one to be the likely one

---A taxi node close to a place.
---@class GossipNode
---@field id number
---@field yards? number How far it is, not known for the ones that are only reachable.

---A taxi node that is known to be a distance from a place.
---@class GossipNearNode : GossipNode
---@field yards number

---@class GossipCandidate
---@field from number The taxi node the flight starts at.
---@field to number The taxi node it ends at.
---@field estimate number The seconds the simulation gives it.
---@field error number The estimate minus the seconds the flight took.
---@field startYards number How far the start was from the taxi node.
---@field endYards? number How far the end was from the taxi node.
---@field named boolean If the option that was chosen has the name of the place the flight goes to in it.

---@param ctx AnalysisContext
---@return fun(entries: GossipFlightRecord[], loadData: TaxiDataLoader, getClient: (fun(record: { flavor?: TaxiTimerLib-1.0_GameFlavor, project?: number }): TaxiTimerLib-1.0_GameFlavor), analyses: FlightAnalysis[], known: table<string, table<number, number[]>>): GossipDbEntry[]
return function(ctx)
	local util = ctx.util
	local printf, warn = util.printf, util.warn
	local format, abs, sqrt = string.format, math.abs, math.sqrt

	-- the taxi nodes of the map that are close to a place, nearest first
	---@param data TaxiData
	---@param x number
	---@param y number
	---@param map number
	---@param yards number
	---@return GossipNearNode[]
	local function nodesNear(data, x, y, map, yards)
		local found = {} ---@type GossipNearNode[]
		for id, node in pairs(data.nodes) do
			if node.map == map then
				local dx, dy = node.x - x, node.y - y
				local distance = sqrt(dx * dx + dy * dy)
				if distance <= yards and data.paths[id] then
					found[#found + 1] = { id = id, yards = distance }
				end
			end
		end
		table.sort(found, function(a, b)
			return a.yards < b.yards
		end)
		return found
	end

	-- `UnitPosition` gives y before x, and the places in the entries are what it gave. Which one matches the taxi nodes is found by trying both.
	---@param x number
	---@param y number
	---@param map number
	---@param data TaxiData
	---@return GossipNearNode[] starts
	---@return boolean swap
	local function findStarts(x, y, map, data)
		local best, bestSwap = {}, false
		for _, swap in ipairs({ false, true }) do
			local found = nodesNear(data, swap and y or x, swap and x or y, map, START_YARDS)
			if #found > 0 and (#best == 0 or found[1].yards < best[1].yards) then
				best, bestSwap = found, swap
			end
		end
		return best, bestSwap
	end

	-- if the flight ended where the game gives no position (a loading screen or an instance), so it is not known where it landed and the seconds it flew are only the start of it
	---@param entry GossipFlightRecord
	---@return boolean
	local function endedUnseen(entry)
		local landing = entry.landing
		return not landing or not landing.x or not landing.y or (landing.x == 0 and landing.y == 0)
	end

	-- the text of what the player chose
	---@param entry GossipFlightRecord
	---@return string
	local function chosenText(entry)
		local choices = type(entry.choices) == "table" and entry.choices or {}
		local choice = choices[#choices]
		return choice and choice.name and choice.name:lower() or ""
	end

	-- the name of a taxi node without the name of where it is
	---@param name string
	---@return string
	local function baseName(name)
		return ((name:match("^([^,]+)")) or name):lower()
	end

	---@param entry GossipFlightRecord
	---@param data TaxiData
	---@return GossipCandidate[]? candidates Nothing if the place of the flight is not known.
	---@return string? why
	local function findCandidates(entry, data)
		local place = entry.start
		local x, y, map = place.x, place.y, place.map
		if not x or not y or not map then
			return nil, "no position was seen at the start (the game gives none in instances)"
		end
		local starts, swap = findStarts(x, y, map, data)
		if #starts == 0 then
			return nil, format("no taxi node with a path within %d yards of where it started", START_YARDS)
		end
		local landing = entry.landing
		local ends = {} ---@type GossipNearNode[]
		if landing and landing.x and landing.y and landing.map and not endedUnseen(entry) then
			ends = nodesNear(data, swap and landing.y or landing.x, swap and landing.x or landing.y, landing.map, END_YARDS)
		end
		local seconds = entry.duration
		local text = chosenText(entry)
		local candidates = {} ---@type GossipCandidate[]
		local lib = data.lib
		for _, from in ipairs(starts) do
			local destinations = ends ---@type GossipNode[]
			if #destinations == 0 then
				destinations = {}
				for to in pairs(data.paths[from.id]) do
					destinations[#destinations + 1] = { id = to }
				end
			end
			for _, to in ipairs(destinations) do
				if to.id ~= from.id and data.paths[from.id][to.id] then
					local ok, info = pcall(lib.GetFlightInfoFromNodes, { { nodeID = from.id }, { nodeID = to.id } }, nil, 1, nil, entry.faction)
					if ok and info then
						candidates[#candidates + 1] = {
							from = from.id,
							to = to.id,
							estimate = info.duration,
							error = seconds and info.duration - seconds or 0,
							startYards = from.yards,
							endYards = to.yards,
							named = text ~= "" and text:find(baseName(data.nodeName(to.id)), 1, true) ~= nil,
						}
					end
				end
			end
		end
		table.sort(candidates, function(a, b)
			-- the place the option names comes first
			if a.named ~= b.named then
				return a.named
			end
			if seconds and abs(a.error) ~= abs(b.error) then
				return abs(a.error) < abs(b.error)
			end
			return a.startYards + (a.endYards or 0) < b.startYards + (b.endYards or 0)
		end)
		return candidates
	end

	-- the option that was most likely the one: the last choice before the flight
	---@param entry GossipFlightRecord
	---@return GossipChoiceRecord?
	local function lastChoice(entry)
		return type(entry.choices) == "table" and entry.choices[#entry.choices] or nil
	end

	---@param entry GossipFlightRecord
	---@return string
	local function describeOptions(entry)
		local names = {} ---@type string[]
		for _, option in ipairs(entry.options or {}) do
			names[#names + 1] = format("%s [%s]", option.name or "?", tostring(option.id or "secret"))
		end
		return #names > 0 and table.concat(names, "; ") or "none seen"
	end

	-- the taxi map the recorded flights that have a taxi node in their route were on
	---@param analyses FlightAnalysis[]
	---@param node number
	---@return number? area
	local function areaOf(analyses, node)
		local counts = {} ---@type table<number, number>
		local best ---@type number?
		for _, a in ipairs(analyses) do
			local area = a.record.area
			if area and not a.incomplete then
				for _, id in ipairs(a.record.route or {}) do
					if id == node then
						counts[area] = (counts[area] or 0) + 1
						if not best or counts[area] > counts[best] then
							best = area
						end
						break
					end
				end
			end
		end
		return best
	end

	return function(entries, loadData, getClient, analyses, known)
		local resolved = {} ---@type GossipDbEntry[]
		if #entries == 0 then
			return resolved
		end
		printf("\n%d gossip flight%s (a gossip option put the player on a flight we have nothing for)\n", #entries, #entries == 1 and "" or "s")
		for index, entry in ipairs(entries) do
			local data, err = loadData(getClient(entry))
			printf("\n%d. %s%s, %s%s\n", index, os.date("!%Y-%m-%d %H:%M", entry.time) or "?", entry.faction and (" " .. entry.faction) or "",
				entry.npcName or "unknown npc", entry.npcID and format(" (%s %d)", tostring(entry.npcType), entry.npcID) or "")
			printf("   options in the window: %s\n", describeOptions(entry))
			local choice = lastChoice(entry)
			if choice then
				printf("   last choice %s sec before: %s [%s], index %s\n", tostring(choice.ago), choice.name or "?", tostring(choice.id or "secret"), tostring(choice.index))
			end
			if entry.duration then
				printf("   flew for %.1f sec\n", entry.duration)
			else
				print("   no landing was seen (logged out, or it is still the flight in progress)")
			end
			local unseen = entry.duration ~= nil and endedUnseen(entry)
			if unseen then
				print("   it ended where the game gives no position (a loading screen or an instance), so it flew longer than that and it is not known where it landed")
			end
			if not data then
				warn("   no taxi data: %s", tostring(err))
			else
				local candidates, why = findCandidates(entry, data)
				if not candidates then
					printf("   cannot tell: %s\n", tostring(why))
				elseif #candidates == 0 then
					print("   no path between the taxi nodes close to where it started and ended")
				else
					local first, second = candidates[1], candidates[2]
					-- a flight that ended in a loading screen is longer than the seconds it was seen for, so a flight is not too long for it
					local close = entry.duration and (abs(first.error) <= CLOSE_SECONDS or (unseen and first.error >= -CLOSE_SECONDS))
					local likely = close and (first.named or not second or abs(second.error) - abs(first.error) >= APART_SECONDS)
					for i = 1, math.min(MAX_SHOWN, #candidates) do
						local c = candidates[i]
						printf("   %s %s (%d) > %s (%d): %.1f sec%s, %.0f yd from the start%s%s\n", i == 1 and likely and "likely" or "      ", data.nodeName(c.from), c.from, data.nodeName(c.to), c.to,
							c.estimate, entry.duration and format(" (%+.1f)", c.error) or "", c.startYards, c.endYards and format(", %.0f yd from the end", c.endYards) or "", c.named and ", the option names it" or "")
					end
					if #candidates > MAX_SHOWN then
						printf("   and %d more\n", #candidates - MAX_SHOWN)
					end
					if likely and choice and choice.id then
						local flavor = getClient(entry)
						local has = known[flavor] and known[flavor][choice.id]
						local fromArea, toArea = areaOf(analyses, first.from), areaOf(analyses, first.to)
						if has then
							printf("   already in GossipToFlight: %s > %s%s\n", data.nodeName(has[2]), data.nodeName(has[4]), (has[2] == first.from and has[4] == first.to) and "" or ", which is not what this flight says")
						elseif unseen and not first.named then
							print("   not written: it ended unseen and the option does not name the place, so it could be another flight that takes longer")
						elseif not fromArea or not toArea then
							printf("   to add to GossipToFlight: [%d] = { %s, %d, %s, %d }, -- %s > %s (no recorded flight tells the taxi map of %s)\n", choice.id, tostring(fromArea or "<taxi map>"), first.from, tostring(toArea or "<taxi map>"), first.to, data.nodeName(first.from), data.nodeName(first.to), fromArea and data.nodeName(first.to) or data.nodeName(first.from))
						else
							printf("   to add to GossipToFlight: [%d] = { %d, %d, %d, %d }, -- %s > %s\n", choice.id, fromArea, first.from, toArea, first.to, data.nodeName(first.from), data.nodeName(first.to))
							resolved[#resolved + 1] = { flavor = flavor, id = choice.id, fromArea = fromArea, from = first.from, toArea = toArea, to = first.to, comment = format("%s > %s", data.nodeName(first.from), data.nodeName(first.to)) }
						end
					end
				end
			end
		end
		return resolved
	end
end
