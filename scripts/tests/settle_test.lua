-- Runs the code that settles the suggestions on flights made up for it: a change is left out where a flight would be further off with it, on its paths or as a whole.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local shim = dofile(ROOT .. "scripts/src/shared/shim.lua")
local lib = assert(shim.library(ROOT, "forever"))
local util = dofile(ROOT .. "scripts/src/shared/util.lua")
local ctx = { util = util, dir = ROOT .. "scripts", dataDir = ROOT .. "scripts/data", root = ROOT }
local common = dofile(ROOT .. "scripts/src/analysis/suggest/common.lua")(ctx)
local held = dofile(ROOT .. "scripts/src/analysis/held.lua")
local settle = dofile(ROOT .. "scripts/src/analysis/suggest/settle.lua")(ctx, common)

local AREA = 1463

local function duration(route)
  local nodes = {}
  for i, id in ipairs(route) do nodes[i] = { nodeID = id } end
  return assert(lib.GetFlightInfoFromGeometry(lib.GetFlightGeometry(nodes), AREA)).duration, lib.GetFlightGeometry(nodes).points
end

-- Stormwind to Ironforge, alone and on the way to Thelsamar
local alone, passing = { 2, 6 }, { 2, 6, 8 }
local _, points = duration(alone)
local path = points[1].pathId
local sim = lib.Sim
local keepSpeeds, keepRamps = sim.PATH_SPEEDS[path], sim.PATH_RAMPS[path]
sim.PATH_SPEEDS[path], sim.PATH_RAMPS[path] = nil, nil

local speeds = string.format("    add to PATH_SPEEDS:    [%d] = { [1] = 20 }, -- a path (flight 1)", path)
local ramps = string.format("    add to PATH_RAMPS:    [%d] = { landing = { 10 } }, -- a path (flight 1)", path)

-- how long the flights take with the lines as the sim file
local function with(lines, route)
  sim.PATH_SPEEDS[path] = lines.speeds and { [1] = 20 } or nil
  sim.PATH_RAMPS[path] = lines.ramps and { landing = { 10 } } or nil
  local seconds = duration(route)
  sim.PATH_SPEEDS[path], sim.PATH_RAMPS[path] = nil, nil
  return seconds
end

-- a flight that took the seconds, with what its paths are off by in all (the whole flight where it is not given)
local function flight(index, route, seconds, pathsOff)
  return {
    index = index, incomplete = false, track = { 1, 2 }, actual = seconds, jumpTime = 0,
    record = { area = AREA, route = route },
    data = { pathName = function(id) return "path " .. id end },
    routeName = function() return table.concat(route, " > ") end,
    pathsOff = pathsOff or function() return nil end,
    legs = function() return nil end,
  }
end

local function waits(line)
  return line:find(held.WORSE, 1, true) ~= nil
end

-- a change that brings its flight closer and leaves the other as it is is written
do
  local lines = { speeds }
  settle(lib, { flight(1, alone, with({ speeds = true }, alone)), flight(2, { 6, 8 }, (duration({ 6, 8 }))) }, lines, {})
  check(lines[1] == speeds, "a change no flight is further off with is written as it is")
end

-- a flight that is further off as a whole with it has it left out
do
  local lines = { speeds }
  settle(lib, { flight(1, alone, with({ speeds = true }, alone)), flight(2, passing, (duration(passing))) }, lines, {})
  check(waits(lines[1]) and lines[1]:find("flight 2", 1, true) ~= nil, "a change a flight is further off with as a whole is left out, and says which flight")
end

-- so does one whose paths are further off with it while the flight as a whole is not
do
  local lines = { speeds }
  local paths = function() return sim.PATH_SPEEDS[path] and 5 or 0 end
  settle(lib, { flight(1, alone, with({ speeds = true }, alone)), flight(2, { 6, 8 }, duration({ 6, 8 }), paths) }, lines, {})
  check(waits(lines[1]), "a change the paths of a flight are further off with is left out where the flight as a whole is the same")
end

-- and one whose paths are closer with it while the flight as a whole is further off
do
  local lines = { speeds }
  local paths = function() return sim.PATH_SPEEDS[path] and 0 or 5 end
  settle(lib, { flight(1, alone, with({ speeds = true }, alone)), flight(2, passing, duration(passing), paths) }, lines, {})
  check(waits(lines[1]), "a change a flight is further off with as a whole is left out where its paths are closer")
end

-- the speeds of a path and its speeds of taking off and landing are left out together
do
  local lines = { speeds, ramps }
  local both = with({ speeds = true, ramps = true }, alone)
  -- the flight that passes does not land on the path, so only the speeds make it further off
  check(math.abs(with({ ramps = true }, passing) - duration(passing)) < 0.01, "the flight that passes is not changed by the landing")
  settle(lib, { flight(1, alone, both), flight(2, passing, (duration(passing))) }, lines, {})
  check(waits(lines[1]), "the speeds a flight is further off with are left out")
  check(waits(lines[2]), "and the speeds of taking off and landing of the same path with them")
end

-- the entries of a network do nothing without its speed, so they are left out with it
do
  local towers = { 84, 85 } -- the towers of the Eastern Plaguelands are a network
  local speed = "    add to NETWORK_SPEEDS:    [84] = 60, -- a network"
  local spacing = "    add to NETWORK_SPACING:    [84] = { { 60, 20 } }, -- a network"
  local lines = { speed, spacing }
  settle(lib, { flight(1, towers, (duration(towers))) }, lines, {})
  check(waits(lines[1]), "the speed of a network its flight is further off with is left out")
  check(waits(lines[2]) and lines[2]:find("the speed of its network is left out", 1, true) ~= nil, "and what else is of the network with it")
end

sim.PATH_SPEEDS[path], sim.PATH_RAMPS[path] = keepSpeeds, keepRamps

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
