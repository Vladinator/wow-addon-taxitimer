-- Runs the checkpoints of the library over the route of every recorded flight, and checks that no two taxi nodes of a route end up at the same place on the bar (the short paths between the taxi nodes of a small place like the labyrinth did that once, which left a taxi node without a notch and a stop that was asked for there without a place on the bar).
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local shim = dofile(ROOT .. "scripts/src/shared/shim.lua")
local globals = shim.savedvariables(ROOT .. "scripts/data/recordings.lua")
local flights = globals and globals.TaxiTimerDB and globals.TaxiTimerDB.flights or {}
check(#flights > 0, "there are recorded flights to look at")

local libs = {} ---@type table<string, any>

local checked, collapsed, first = 0, 0, nil
for index, flight in ipairs(flights) do
  local flavor = flight.flavor or "mainline"
  if libs[flavor] == nil then
    libs[flavor] = shim.library(ROOT, flavor) or false
  end
  local lib = libs[flavor]
  if lib and type(flight.route) == "table" and #flight.route >= 3 and flight.area then
    local nodes = {}
    for i, id in ipairs(flight.route) do
      nodes[i] = { nodeID = id }
    end
    local info = lib.GetFlightInfoFromGeometry(lib.GetFlightGeometry(nodes, nil, nil, flight.trips), flight.area, flight.speedModifier)
    if info then
      checked = checked + 1
      local checkpoints = lib.GetFlightCheckpoints(info)
      for k = 2, #checkpoints - 1 do
        if checkpoints[k].pointIndex == checkpoints[k - 1].pointIndex and checkpoints[k].nodeID ~= checkpoints[k - 1].nodeID then
          collapsed = collapsed + 1
          first = first or string.format("flight %d at its taxi node %d", index, k)
          break
        end
      end
    end
  end
end
check(checked > 0, "there are routes with taxi nodes along the way to look at")
check(collapsed == 0, string.format("%d recorded routes have two taxi nodes at the same place on the bar, like %s", collapsed, tostring(first)))

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
