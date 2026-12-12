local MAJOR, MINOR = "TaxiTimerLib-1.0", 1
local lib = LibStub(MAJOR, true)
if not lib then return end

local api = {} ---@class TaxiTimerLib-1.0_GameAPI

--
-- MARK: Taxi map
--

---@class TaxiTimerLib-1.0_TaxiMap
---@field public areaID? number The taxi map.
---@field public from? TaxiNodeInfo The taxi node the player is at.
---@field public nodes table<number, TaxiNodeInfo> The taxi nodes of the taxi map by slot, which is what the routes of the game are made of.
---@field public otherNodes table<number, TaxiNodeInfo> The taxi nodes by slot from other maps, for slots `nodes` lacks.
---@field public otherMaps table<number, boolean> The maps already searched for `otherNodes`.
---@field public shown table<number, boolean> The ids of the taxi nodes in `nodes` and `otherNodes`.
---@field public otherConflict? boolean If a map had slots that disagree with ours and was skipped.

-- The taxi map as it was last looked at.
api.TaxiMap = { nodes = {}, otherNodes = {}, otherMaps = {}, shown = {} } ---@type TaxiTimerLib-1.0_TaxiMap
local TaxiMap = api.TaxiMap

-- Makes `TaxiMap.shown` match the taxi nodes that are known now, which is the same table every time so a route does not have to make one.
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

-- Checks if the taxi map is known, and the taxi node the player is at.
---@return boolean
function api.IsTaxiMapValid()
	return not not (TaxiMap.areaID and TaxiMap.areaID > 0 and TaxiMap.from and next(TaxiMap.nodes))
end

-- Looks at the taxi map the game has open, if it has not been looked at (or it is another taxi map now).
---@param forceUpdate? boolean Look at it again even if it was looked at, like when the taxi map is opened.
---@return boolean updated If it was looked at again.
function api.UpdateTaxiMap(forceUpdate)
	local areaID = GetTaxiMapID()

	if not forceUpdate and api.IsTaxiMapValid() and areaID == TaxiMap.areaID then
		return false
	end

	-- where we are is kept when the taxi map changes, as the other map does not have the taxi node we are at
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

-- Adds the taxi nodes of another map for slots we lack, unless its slots disagree with ours.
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

-- All continents, then all zones. `GetAllTaxiNodes` only returns the slots on the map asked for, so nodes on
-- another map or layer (like Zaralek Cavern) need that map's id.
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

-- Finds the taxi nodes of route slots that are on another map, searching maps until none are missing.
---@param slots number[] The slots of the route.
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

-- Returns the taxi node of a slot, which can be on another map than the taxi map we are on.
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

-- Returns what the flight path mount is made to fly faster or slower by, going by the spells the player knows.
-- The `SPEED_MODIFIERS` of the sim file of the game, like Frequent Flier in Classic Era's seasonal realms.
---@return number
function api.GetSpeedModifier()
	local modifiers = lib.Sim and lib.Sim.SPEED_MODIFIERS
	local modifier = 1

	if modifiers then
		---@diagnostic expect-next-line: deprecated
		local IsSpellKnown = _G["IsSpellKnown"] or (C_SpellBook and C_SpellBook.IsSpellKnown) ---@type (fun(spell: number, ...: any): boolean)?

		for i = 1, #modifiers do
			local entry = modifiers[i]

			if IsSpellKnown and IsSpellKnown(entry.spellId) then
				modifier = modifier * entry.multiplier
			end
		end
	end

	return modifier
end

--
-- MARK: Flight information
--

-- Asks the game for the route to the taxi node and returns the taxi nodes of it that the taxi map shows, with the start and the destination.
---@param to? TaxiNodeInfo The taxi node to fly to.
---@param from? TaxiNodeInfo The taxi node to fly from, the one the player is at if there is none.
---@return TaxiTimerLib-1.0_TaxiRouteNode[]? nodes
---@return number? numRoutes How many flights the game says the route is made of, which includes the ones to taxi nodes that are not shown.
---@return table<number, boolean>? shown The ids of the taxi nodes the taxi map shows.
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

		-- taxi nodes that are never shown on the taxi map (like the tunnels into Zaralek Cavern) are not in the list, so only
		-- the ones we have are used and the simulation finds the way between them.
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

	-- the start and the destination are known even if the taxi map has no slot for them (the destination can be on another taxi map than the one we are on)
	if not HasNode(from) then
		table.insert(nodes, 1, from)
	end

	if not HasNode(to) then
		nodes[#nodes + 1] = to
	end

	-- the taxi nodes the taxi map shows, a taxi node in between that is not one of them is one the game does not show (like one that is phased out)
	return nodes, numRoutes, TaxiMap.shown
end

-- Asks the game for the route to the taxi node and returns what the flight is estimated to be like.
---@param to? TaxiNodeInfo The taxi node to fly to.
---@param from? TaxiNodeInfo The taxi node to fly from, the one the player is at if there is none.
---@param areaID? number The taxi map to use the speed of, the taxi map that is open if there is none.
---@return TaxiTimerLib-1.0_FlightInfo?
function api.GetFlightInfoToNode(to, from, areaID)
	local nodes, _, shown = api.GetRouteNodes(to, from)
	if not nodes then
		return
	end
	local faction = UnitFactionGroup("player")
	return lib.GetFlightInfoFromNodes(nodes, areaID or TaxiMap.areaID, api.GetSpeedModifier(), shown, faction)
end

-- Finds a taxi node of a taxi map by its id.
-- The game lists the taxi nodes of a taxi map without being at it, so this works anywhere.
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

-- Returns what a flight is estimated to be like going by the taxi nodes alone.
-- This is used for flights that the game starts in other ways than through the taxi map system.
-- The speed is the one of the taxi map the flight starts from, the taxi map it ends on is only where the name of the last taxi node is looked for.
---@param nodeIDs number[] The taxi nodes of the route in the order they are flown, the first is where it starts.
---@param fromAreaId? number The taxi map the flight starts from, whose speed is used.
---@param toAreaId? number The taxi map the flight ends on, if it is not the same.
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
---@param fromSlotIndex? number Only if you wish to check the travel time from another starting node.
---@param areaID? number Only if you know you wish to override calculations with another areaID than the current TaxiMap provided one.
---@param forceUpdateState? boolean Only if you know the state is stale, otherwise the taxi map is looked at when it is opened.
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
---@param dropZeroHours? boolean If the hours are left out when there are none.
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
---@param dropZeroHours? boolean If the hours are left out when there are none, which is the default.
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
