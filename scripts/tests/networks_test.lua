-- Checks the isolated networks of the db files (taxi nodes no path leads from to the rest of their continent) and that the library flies them by their own entries.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local shim = dofile(ROOT .. "scripts/src/shared/shim.lua")

-- no path of a game leads out of a network or into one
local function closed(lib)
  local db = lib.DB
  for _, chunk in ipairs(db.taxipath) do
    for _, path in ipairs(chunk) do
      local from, to = path[db.TAXIPATH.FROMTAXINODE], path[db.TAXIPATH.TOTAXINODE]
      if from ~= 0 and to ~= 0 and lib.GetIsolatedNetwork(from) ~= lib.GetIsolatedNetwork(to) then
        return false
      end
    end
  end
  return true
end

local lib = assert(shim.library(ROOT, "mainline"))
local eagles = 1838 -- the Great Eagles of the hunters, called by the lowest of their taxi nodes
do
  for _, node in ipairs({ 1838, 1839, 1840, 1841, 1845, 1846, 1847, 1848, 1850 }) do
    check(lib.GetIsolatedNetwork(node) == eagles, "taxi node " .. node .. " is of the network of the Great Eagles")
  end
  check(lib.GetIsolatedNetwork(1760) == nil and lib.GetIsolatedNetwork(1719) == nil, "the taxi nodes of the Broken Isles beside them are of none")
  check(lib.GetIsolatedNetwork(2) == nil and lib.GetIsolatedNetwork(23) == nil, "nor are those of the old continents, of either faction")
  check(lib.GetIsolatedNetwork(2052) == 2052, "the ferries of Kul Tiras are a network")
  check(closed(lib), "no path leads out of a network")
end

-- the flights of a network go by its own entries once the sim file has them, and by the taxi map until then
do
  local sim = lib.Sim
  local function seconds()
    return assert(lib.GetFlightInfoFromGeometry(lib.GetFlightGeometry({ { nodeID = 1848 }, { nodeID = 1847 } }), 993)).duration
  end
  local keepSpeed, keepRamps, keepPaths = sim.NETWORK_SPEEDS[eagles], sim.NETWORK_RAMPS[eagles], sim.PATH_RAMPS
  sim.NETWORK_SPEEDS[eagles], sim.NETWORK_RAMPS[eagles], sim.PATH_RAMPS = nil, nil, {}
  local ofMap = seconds()
  sim.NETWORK_RAMPS[eagles] = { takeoff = { 5 }, landing = {} }
  check(seconds() == ofMap, "a network with no speed of its own is flown by its taxi map")
  sim.NETWORK_RAMPS[eagles] = nil
  sim.NETWORK_SPEEDS[eagles] = sim.AREA_SPEEDS[993]
  check(seconds() < ofMap - 1, "one with a speed of its own does not speed up after taking off as its taxi map does")
  sim.NETWORK_RAMPS[eagles] = sim.AREA_RAMPS[993]
  check(math.abs(seconds() - ofMap) < 0.01, "and does with the same entries as its taxi map")
  sim.NETWORK_SPEEDS[eagles], sim.NETWORK_RAMPS[eagles], sim.PATH_RAMPS = keepSpeed, keepRamps, keepPaths
end

-- the taxi nodes of one faction are not a network beside those of the other
for _, game in ipairs({ "forever", "vanilla" }) do
  local old = assert(shim.library(ROOT, game))
  check(old.GetIsolatedNetwork(23) == nil and old.GetIsolatedNetwork(2) == nil and old.GetIsolatedNetwork(10) == nil, "the taxi nodes of a faction are no network in " .. game)
  check(closed(old), "no path leads out of a network in " .. game)
end

-- what the sim files have for a network is for one the db file has: a network is called by its lowest taxi node, which another build of the game can change
for _, game in ipairs({ "mainline", "classic", "forever", "vanilla" }) do
  local of = assert(shim.library(ROOT, game))
  for _, name in ipairs({ "NETWORK_SPEEDS", "NETWORK_RAMPS", "NETWORK_SPACING" }) do
    for network in pairs(of.Sim[name]) do
      check(of.DB.taxinetworks[network] ~= nil, name .. " of " .. game .. " has " .. network .. ", which is a network of its db file")
      check(of.Sim.NETWORK_SPEEDS[network] ~= nil, name .. " of " .. game .. " has " .. network .. ", which has a speed (it does nothing without)")
    end
  end
end

if failures == 0 then print("all good") end
return failures
