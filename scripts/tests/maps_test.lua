-- A flight that crosses to the map of another taxi map goes by that taxi map there (`MAP_AREAS`), and the analysis finds those maps.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local shim = dofile(ROOT .. "scripts/src/shared/shim.lua")
local util = dofile(ROOT .. "scripts/src/shared/util.lua")

local CAVERN, ISLES = 2454, 2444 -- the game maps of Zaralek Cavern and the Dragon Isles
local CAVERN_AREA, ISLES_AREA = 2175, 2057 -- and their taxi maps

-- the library, with only the speeds and ramps of the two taxi maps
do
  local lib = assert(shim.library(ROOT, "mainline"))
  local sim = lib.Sim
  sim.PATH_SPEEDS, sim.PATH_RAMPS, sim.PATH_SHARES, sim.NODE_SPEEDS, sim.AREA_SPACING = {}, {}, {}, {}, {}
  sim.AREA_SPEEDS = { [CAVERN_AREA] = 40, [ISLES_AREA] = 50 }
  sim.AREA_RAMPS = { [CAVERN_AREA] = { takeoff = {}, landing = { 25 } } }
  local slow, fast, landing = lib.Speed(CAVERN_AREA), lib.Speed(ISLES_AREA), 25 * lib.TAXI_SPEED_SCALE

  -- the speeds flown on each of the two maps
  local function speeds(nodes, area)
    local geometry = lib.GetFlightGeometry(nodes)
    local info = assert(lib.GetFlightInfoFromGeometry(geometry, area))
    local on = { [CAVERN] = {}, [ISLES] = {} }
    for i, step in ipairs(info.steps) do
      on[info.points[i].map][step.speed] = true
    end
    return on, info, geometry
  end
  -- if the speeds flown on a map are these and no other
  local function only(flown, ...)
    local count = 0
    for _ in pairs(flown) do count = count + 1 end
    for _, speed in ipairs({ ... }) do
      if not flown[speed] then return false end
    end
    return count == select("#", ...)
  end
  local out = { { nodeID = 2865 }, { nodeID = 2876 }, { nodeID = 2877 }, { nodeID = 2789 }, { nodeID = 2775 } } -- Dragonscale Camp to Iskaara
  local back = { { nodeID = 2775 }, { nodeID = 2789 }, { nodeID = 2794 }, { nodeID = 2874 }, { nodeID = 2875 }, { nodeID = 2865 } }

  sim.MAP_AREAS = {}
  local on = speeds(out, CAVERN_AREA)
  check(only(on[ISLES], slow, landing), "without the maps, a flight keeps the speed and the landing it began with")

  sim.MAP_AREAS = { [CAVERN] = CAVERN_AREA, [ISLES] = ISLES_AREA }
  local info, geometry
  on, info, geometry = speeds(out, CAVERN_AREA)
  check(only(on[CAVERN], slow), "with them it flies the map it began on as before")
  check(only(on[ISLES], fast), "and the other map at the speed of its taxi map, landing as flights do there")
  check(info.dynamicSpeed, "its speed changes in flight")
  check(lib.GetPointArea(geometry, 1, CAVERN_AREA) == CAVERN_AREA and lib.GetPointArea(geometry, #geometry.points, CAVERN_AREA) == ISLES_AREA, "each point says which taxi map it goes by")

  on = speeds(back, ISLES_AREA)
  check(only(on[ISLES], fast), "the way back flies the map it began on at its speed")
  check(only(on[CAVERN], slow, landing), "and the cavern at the cavern's, slowing to land as flights do there")

  sim.NODE_SPEEDS = { [2865] = 45 }
  on = speeds(out, CAVERN_AREA)
  check(only(on[ISLES], 45 * lib.TAXI_SPEED_SCALE, landing) and only(on[CAVERN], 45 * lib.TAXI_SPEED_SCALE), "a flight on the mount of its taxi node keeps that speed and the landing it began with on every map")
end

-- the analysis: maps flights cross between, where the flights that begin on each are of different taxi maps
do
  local common = dofile(ROOT .. "scripts/src/analysis/suggest/common.lua")({ util = util, dir = ROOT .. "scripts" })
  local maps = dofile(ROOT .. "scripts/src/analysis/suggest/maps.lua")({ util = util }, common)
  local function flight(area, home, other, incomplete)
    local geometry = { points = { { map = home } }, maps = { [home] = true, [other or home] = true } }
    return { record = { area = area, route = { home } }, incomplete = incomplete, data = { nodeName = function(node) return "node " .. node end }, geometry = function() return geometry end }
  end
  local lib = { Sim = { MAP_AREAS = {} } }

  local lines, restores = maps(lib, { flight(10, 1, 2), flight(20, 2), flight(30, 3, 4), flight(30, 4), flight(50, 5, 6) })
  check(#lines == 2 and lines[1]:find("add to MAP_AREAS:    [1] = 10, -- where node 1 is (", 1, true) and lines[2]:find("add to MAP_AREAS:    [2] = 20,", 1, true), "two maps of different taxi maps that a flight crosses between are found")
  check(lib.Sim.MAP_AREAS[1] == 10 and lib.Sim.MAP_AREAS[2] == 20 and lib.Sim.MAP_AREAS[3] == nil and lib.Sim.MAP_AREAS[5] == nil, "not maps of the same taxi map, or one no flight begins on")
  for i = #restores, 1, -1 do restores[i]() end
  check(next(lib.Sim.MAP_AREAS) == nil, "and they are only in place while the rest is suggested")

  lines = maps(lib, { flight(10, 1, 2), flight(20, 2), flight(21, 2) })
  check(#lines == 0, "a map whose flights are of more than one taxi map is left out")
  lines = maps(lib, { flight(10, 1, 2, true), flight(20, 2) })
  check(#lines == 0, "and a flight that did not get there says nothing")

  lib.Sim.MAP_AREAS = { [1] = 10, [2] = 20 }
  lines = maps(lib, { flight(10, 1, 2), flight(20, 2) })
  check(#lines == 0, "what the sim file has already is not suggested again")
  lines = maps(lib, { flight(10, 1, 2), flight(20, 2), flight(21, 2) })
  check(#lines == 1 and lines[1]:find("remove from MAP_AREAS:    [2] = ...", 1, true), "a map of the sim file whose flights no longer agree is taken out")
end

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
