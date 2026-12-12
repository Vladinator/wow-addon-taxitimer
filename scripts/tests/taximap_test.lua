-- Runs the taxi map of the game API of the library with a stand-in for the game: a flight master whose taxi map lists two taxi
-- nodes, and a third that is only listed on another map (like the ones of Zaralek Cavern from the Dragon Isles).
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local function read(path)
  local f = assert(io.open(path, "rb"))
  local t = f:read("a"):gsub("\r\n", "\n")
  f:close()
  return t
end

local CURRENT, REACHABLE = 0, 1

-- the game: taxi map 10 with the taxi nodes at slots 1 and 2, and the zone 20 with the one at slot 3
local function rig()
  local r = { asked = {}, at = 1 }
  local function nodes(mapID)
    r.asked[#r.asked + 1] = mapID
    if mapID == 10 then
      return {
        { nodeID = 101, slotIndex = 1, name = "Here", state = r.at == 1 and CURRENT or REACHABLE },
        { nodeID = 102, slotIndex = 2, name = "There", state = r.at == 2 and CURRENT or REACHABLE },
      }
    elseif mapID == 20 then
      return { { nodeID = 103, slotIndex = 3, name = "Below", state = REACHABLE } }
    end
    return {}
  end
  local seen = {}
  local lib = {
    GetFlightInfoFromNodes = function(route) seen.route = route return { duration = 1 } end,
    SetGameAPI = function(api) r.api = api end,
  }
  local env = {
    type = type, next = next, pairs = pairs, ipairs = ipairs, table = { wipe = function(t) for k in pairs(t) do t[k] = nil end end, insert = table.insert },
    floor = math.floor,
    LibStub = function() return lib end,
    GetTaxiMapID = function() return 10 end,
    C_TaxiMap = { GetAllTaxiNodes = nodes },
    C_Map = { GetMapChildrenInfo = function(root, mapType)
      if root ~= 946 then return {} end
      return mapType == "continent" and { { mapID = 10 }, { mapID = 11 } } or { { mapID = 20 }, { mapID = 21 } }
    end },
    Enum = { FlightPathState = { Current = CURRENT }, UIMapType = { Continent = "continent", Zone = "zone" } },
    -- the route to slot 3 goes from slot 1 to slot 2 and on to slot 3
    GetNumRoutes = function(slot) return slot == 3 and 2 or 1 end,
    TaxiGetNodeSlot = function(slot, routeIndex, isSource)
      if slot == 3 then
        return routeIndex == 1 and (isSource and 1 or 2) or (isSource and 2 or 3)
      end
      return isSource and 1 or slot
    end,
    UnitFactionGroup = function() return "Horde" end,
  }
  assert(load(read(ROOT .. "libs/TaxiTimerLib/TaxiTimerLib-GameAPI.lua"), "gameapi", "t", env))()
  r.seen = seen
  return r
end

-- the taxi node we are at is the one of the taxi map as it is opened, not the one of the last time
do
  local r = rig()
  r.api.UpdateTaxiMap(true)
  check(r.api.TaxiMap.from and r.api.TaxiMap.from.nodeID == 101, "the taxi node we are at is read when the taxi map opens")
  r.at = 2
  r.api.UpdateTaxiMap()
  check(r.api.TaxiMap.from.nodeID == 101, "it is kept while the taxi map is open")
  r.api.UpdateTaxiMap(true)
  check(r.api.TaxiMap.from.nodeID == 102, "and read again when it opens at another taxi node")
end

-- a slot on another map is found by asking the game, without a frame showing that map
do
  local r = rig()
  r.api.UpdateTaxiMap(true)
  check(r.api.GetNodeFromSlotIndex(2).nodeID == 102 and #r.asked == 1, "a slot of the taxi map we are on asks for no other map")
  local below = r.api.GetNodeFromSlotIndex(3)
  check(below and below.nodeID == 103, "a slot on another map is found")
  local asked = #r.asked
  r.api.GetNodeFromSlotIndex(3)
  check(#r.asked == asked, "and the maps are not asked for again")
  check(r.api.GetNodeFromSlotIndex(9) == nil, "a slot no map has is not found")
end

-- the flight to it has all of its route
do
  local r = rig()
  r.api.UpdateTaxiMap(true)
  local info = r.api.GetFlightInfo(3)
  local route = r.seen.route or {}
  check(info ~= nil, "a flight to a slot on another map has its flight information")
  check(#route == 3 and route[1].nodeID == 101 and route[2].nodeID == 102 and route[3].nodeID == 103, "with the taxi nodes of both maps in the order they are flown")
end

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
