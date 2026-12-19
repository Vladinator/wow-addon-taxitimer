local MAJOR, MINOR = "TaxiTimerLib-1.0", 3
local lib = LibStub(MAJOR, true)
if not lib then return end

local api = {} ---@class TaxiTimerLib-1.0_GameAPI

--
-- MARK: Taxi map
--

---@class TaxiTimerLib-1.0_TaxiMap
---@field public areaID? number The taxi map.
---@field public from? TaxiNodeInfo The taxi node the player is at.
---@field public nodes table<number, TaxiNodeInfo> By slot, which the game's routes are made of.
---@field public otherNodes table<number, TaxiNodeInfo> By slot, from other maps, for slots `nodes` lacks.
---@field public otherMaps table<number, boolean> Maps already searched for `otherNodes`.
---@field public shown table<number, boolean> Ids of the taxi nodes in `nodes` and `otherNodes`.
---@field public otherConflict? boolean If a map was skipped for slots that disagree with ours.

-- The taxi map as it was last looked at.
api.TaxiMap = { nodes = {}, otherNodes = {}, otherMaps = {}, shown = {} } ---@type TaxiTimerLib-1.0_TaxiMap
local TaxiMap = api.TaxiMap

-- Refilled in place: routes share the one table.
local function UpdateShown()
	local shown = TaxiMap.shown
	table.wipe(shown)
	for _, node in pairs(TaxiMap.nodes) do
		shown[node.nodeID] = true
	end
	for _, node in pairs(TaxiMap.otherNodes) do
		shown[node.nodeID] = true
	end
end

-- If the taxi map and the taxi node the player is at are known.
---@return boolean
function api.IsTaxiMapValid()
	return not not (TaxiMap.areaID and TaxiMap.areaID > 0 and TaxiMap.from and next(TaxiMap.nodes))
end

-- Reads the taxi map the game has open, unless already read.
---@param forceUpdate? boolean Read it again, as when the taxi map is opened.
---@return boolean updated
function api.UpdateTaxiMap(forceUpdate)
	local areaID = GetTaxiMapID()

	if not forceUpdate and api.IsTaxiMapValid() and areaID == TaxiMap.areaID then
		return false
	end

	-- kept across a taxi map change: the other map lacks the taxi node we are at
	local from = not forceUpdate and TaxiMap.from or nil

	TaxiMap.areaID, TaxiMap.from = areaID, from
	table.wipe(TaxiMap.nodes)
	table.wipe(TaxiMap.otherNodes)
	table.wipe(TaxiMap.otherMaps)
	TaxiMap.otherConflict = nil

	if not areaID then
		UpdateShown()
		return true
	end

	local nodes = C_TaxiMap.GetAllTaxiNodes(areaID)
	for i = 1, #nodes do
		local node = nodes[i]
		if node.state == Enum.FlightPathState.Current then
			TaxiMap.from = node
		end
		TaxiMap.nodes[node.slotIndex] = node
	end

	UpdateShown()
	return true
end

-- For slots we lack, unless its slots disagree with ours.
---@param mapID number
local function AddTaxiMap(mapID)
	if mapID == TaxiMap.areaID or TaxiMap.otherMaps[mapID] then
		return
	end

	TaxiMap.otherMaps[mapID] = true

	local nodes = C_TaxiMap.GetAllTaxiNodes(mapID)
	if not nodes then
		return
	end

	for i = 1, #nodes do
		local node = nodes[i]
		local known = TaxiMap.nodes[node.slotIndex] or TaxiMap.otherNodes[node.slotIndex]

		if known and known.nodeID ~= node.nodeID then
			TaxiMap.otherConflict = true
			return
		end
	end

	for i = 1, #nodes do
		local node = nodes[i]
		if not TaxiMap.nodes[node.slotIndex] then
			TaxiMap.otherNodes[node.slotIndex] = node
		end
	end
end

-- All continents, then all zones. `GetAllTaxiNodes` only returns the slots on the map asked for,
-- so nodes on another map or layer need that map's id.
local otherTaxiMaps ---@type number[]?

---@return number[]
local function GetOtherTaxiMaps()
	if otherTaxiMaps then
		return otherTaxiMaps
	end

	otherTaxiMaps = {}
	local types = Enum and Enum.UIMapType

	if not C_Map or not C_Map.GetMapChildrenInfo or not types then
		return otherTaxiMaps
	end

	local seen = {} ---@type table<number, boolean>

	-- the cosmic map, and Azeroth for games without one
	for _, mapType in ipairs({ types.Continent, types.Zone }) do
		for _, root in ipairs({ 946, 947 }) do
			local children = C_Map.GetMapChildrenInfo(root, mapType, true)
			if children then
				for _, child in ipairs(children) do
					if not seen[child.mapID] then
						seen[child.mapID] = true
						otherTaxiMaps[#otherTaxiMaps + 1] = child.mapID
					end
				end
			end
		end
	end

	return otherTaxiMaps
end

-- Searches other maps until no slot of the route is missing.
---@param slots number[]
local function FindMissingSlots(slots)
	local function missing()
		for i = 1, #slots do
			if not TaxiMap.nodes[slots[i]] and not TaxiMap.otherNodes[slots[i]] then
				return true
			end
		end
		return false
	end

	if not missing() then
		return
	end

	for _, mapID in ipairs(GetOtherTaxiMaps()) do
		AddTaxiMap(mapID)
		if not missing() then
			break
		end
	end

	UpdateShown()
end

-- Returns the taxi node of a slot, which can be on another map.
---@param slotIndex number
---@return TaxiNodeInfo?
function api.GetNodeFromSlotIndex(slotIndex)
	if type(slotIndex) ~= "number" then
		return
	end
	FindMissingSlots({ slotIndex })
	return TaxiMap.nodes[slotIndex] or TaxiMap.otherNodes[slotIndex]
end

--
-- MARK: Taxi speed
--

-- Returns the multiplier on the taxi mount's speed from spells the player knows (`SPEED_MODIFIERS` of the sim file).
---@return number
function api.GetSpeedModifier()
	local modifiers = lib.Sim and lib.Sim.SPEED_MODIFIERS
	local modifier = 1

	if modifiers then
		---@diagnostic expect-next-line: deprecated
		local IsSpellKnown = (C_SpellBook and C_SpellBook.IsSpellKnown) or _G["IsPlayerSpell"] ---@type (fun(spell: number, ...: any): boolean)?

		if IsSpellKnown then
			for i = 1, #modifiers do
				local entry = modifiers[i]

				if IsSpellKnown(entry.spellId) then
					modifier = modifier * entry.multiplier
				end
			end
		end
	end

	return modifier
end

--
-- MARK: Flight information
--

-- Returns the taxi nodes of the game's route that the taxi map shows, with the start and the destination.
---@param to? TaxiNodeInfo
---@param from? TaxiNodeInfo Defaults to where the player is.
---@return TaxiTimerLib-1.0_TaxiRouteNode[]? nodes
---@return number? numRoutes Flights the game says the route is made of, hidden taxi nodes included.
---@return table<number, boolean>? shown Ids of the taxi nodes the taxi map shows.
function api.GetRouteNodes(to, from)
	from = from or TaxiMap.from

	if not from or not to or from == to then
		return
	end

	local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
	local slotIndex = to.slotIndex
	local numRoutes = GetNumRoutes(slotIndex)

	if type(numRoutes) ~= "number" then
		return -- the taxi map is not open
	end

	-- find the nodes of slots on other maps first
	local slots = {} ---@type number[]
	for routeIndex = 1, numRoutes do
		slots[#slots + 1] = TaxiGetNodeSlot(slotIndex, routeIndex, true)
		slots[#slots + 1] = TaxiGetNodeSlot(slotIndex, routeIndex, false)
	end
	FindMissingSlots(slots)

	local taxiNodes, otherNodes = TaxiMap.nodes, TaxiMap.otherNodes
	local added = {} ---@type table<TaxiNodeInfo, boolean>

	for routeIndex = 1, numRoutes do
		local sourceSlotIndex = TaxiGetNodeSlot(slotIndex, routeIndex, true)
		local destinationSlotIndex = TaxiGetNodeSlot(slotIndex, routeIndex, false)
		local sourceNode = sourceSlotIndex and (taxiNodes[sourceSlotIndex] or otherNodes[sourceSlotIndex])
		local destinationNode = destinationSlotIndex and (taxiNodes[destinationSlotIndex] or otherNodes[destinationSlotIndex])

		-- taxi nodes never shown on the taxi map are not in the list: the simulation finds the way between the ones we have
		if sourceNode and not added[sourceNode] then
			added[sourceNode] = true
			nodes[#nodes + 1] = sourceNode
		end

		if destinationNode and not added[destinationNode] then
			added[destinationNode] = true
			nodes[#nodes + 1] = destinationNode
		end
	end

	---@param node TaxiNodeInfo
	local function HasNode(node)
		for i = 1, #nodes do
			if nodes[i].nodeID == node.nodeID then
				return true
			end
		end
		return false
	end

	-- start and destination are known even without a slot (the destination can be on another taxi map)
	if not HasNode(from) then
		table.insert(nodes, 1, from)
	end

	if not HasNode(to) then
		nodes[#nodes + 1] = to
	end

	-- a taxi node in between that is not in `shown` is one the game hides (like a phased one)
	return nodes, numRoutes, TaxiMap.shown
end

-- Returns the flight estimate for the game's route to the taxi node.
---@param to? TaxiNodeInfo
---@param from? TaxiNodeInfo Defaults to where the player is.
---@param areaID? number Taxi map whose speed is used; defaults to the open one.
---@return TaxiTimerLib-1.0_FlightInfo?
function api.GetFlightInfoToNode(to, from, areaID)
	local nodes, _, shown = api.GetRouteNodes(to, from)
	if not nodes then
		return
	end
	local faction = UnitFactionGroup("player")
	return lib.GetFlightInfoFromNodes(nodes, areaID or TaxiMap.areaID, api.GetSpeedModifier(), shown, faction)
end

-- Finds a taxi node of a taxi map by its id; works anywhere, the game lists them without being there.
---@param areaID number The taxi map.
---@param nodeID number
---@return MapTaxiNodeInfo?
function api.GetTaxiMapNodeByID(areaID, nodeID)
	local children = C_TaxiMap.GetTaxiNodesForMap(areaID)
	if not children then
		return
	end
	for _, node in ipairs(children) do
		if node.nodeID == nodeID then
			return node
		end
	end
end

-- Returns the flight estimate by taxi nodes alone, for flights not started through the taxi map.
-- The speed is that of `fromAreaId`; `toAreaId` is only searched for the name of the last taxi node.
---@param nodeIDs number[] In flight order.
---@param fromAreaId? number
---@param toAreaId? number
---@return TaxiTimerLib-1.0_FlightInfo?
function api.GetFlightInfoFromNodeIDs(nodeIDs, fromAreaId, toAreaId)
	local nodes = {} ---@type TaxiTimerLib-1.0_TaxiRouteNode[]
	for i = 1, #nodeIDs do
		local node = fromAreaId and api.GetTaxiMapNodeByID(fromAreaId, nodeIDs[i])
		if not node and toAreaId and toAreaId ~= fromAreaId then
			node = api.GetTaxiMapNodeByID(toAreaId, nodeIDs[i])
		end
		nodes[i] = { nodeID = nodeIDs[i], name = node and node.name }
	end
	local faction = UnitFactionGroup("player")
	return lib.GetFlightInfoFromNodes(nodes, fromAreaId, api.GetSpeedModifier(), nil, faction)
end

-- Returns what the flight to a slot of the taxi map is estimated to be like.
---@param toSlotIndex number
---@param fromSlotIndex? number To start from another taxi node.
---@param areaID? number To use the speed of another taxi map.
---@param forceUpdateState? boolean If the state is stale; it is read when the taxi map opens.
---@return TaxiTimerLib-1.0_FlightInfo?
function api.GetFlightInfo(toSlotIndex, fromSlotIndex, areaID, forceUpdateState)
	api.UpdateTaxiMap(forceUpdateState)

	local from = fromSlotIndex and api.GetNodeFromSlotIndex(fromSlotIndex) or TaxiMap.from

	if not from then
		return
	end

	local to = api.GetNodeFromSlotIndex(toSlotIndex)

	if not to then
		return
	end

	return api.GetFlightInfoToNode(to, from, areaID)
end

--
-- MARK: Time
--

-- Returns the seconds as a clock, like `1:15` or `1:02:03`.
---@param seconds number
---@param dropZeroHours? boolean Leave out zero hours.
---@return string
function api.FormatDuration(seconds, dropZeroHours)
	local displayZeroHours = not (dropZeroHours and seconds < 3600)

	if SecondsToClock then
		return SecondsToClock(seconds, displayZeroHours)
	end

	local total = floor(seconds)
	local hours = floor(total / 3600)
	local minutes = floor(total % 3600 / 60)

	if hours > 0 or displayZeroHours then
		return ("%d:%02d:%02d"):format(hours, minutes, total % 60)
	end

	return ("%d:%02d"):format(minutes, total % 60)
end

-- Returns the duration of a flight as a clock.
---@param info? TaxiTimerLib-1.0_FlightInfo
---@param dropZeroHours? boolean Leave out zero hours (the default).
---@return string?
function api.GetFlightTime(info, dropZeroHours)
	if type(info) ~= "table" then
		return
	end

	local duration = info.duration
	local distance = info.distance
	local speed = info.speed

	if type(duration) ~= "number" then
		if type(distance) ~= "number" or type(speed) ~= "number" or speed <= 0 then
			return
		end

		duration = distance / speed
	end

	if duration ~= duration or duration < 0 or duration == math.huge then
		return
	end

	if dropZeroHours == nil then
		dropZeroHours = true
	end

	return api.FormatDuration(duration, dropZeroHours)
end

---@diagnostic expect-next-line: deprecated
lib.SetGameAPI(api, MINOR)
