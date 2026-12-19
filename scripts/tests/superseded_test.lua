-- Leaves out the flights of older builds where a route is flown another way since, on made up data.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local util = dofile(ROOT .. "scripts/src/shared/util.lua")
local leaveOut = dofile(ROOT .. "scripts/src/analysis/superseded.lua")({ util = util })

local data = { client = "forever" }
local function flight(build, seconds, modifier)
  return {
    record = { build = build, route = { 2, 9 }, area = 1463, speedModifier = modifier },
    index = build, data = data, actual = seconds, jumpTime = 0, track = {}, steps = {},
    roundSpeed = function(_, speed) return speed end,
    routeName = function() return "Stormwind > Lakeshire" end,
  }
end

-- a flight of a newer build that is shorter only by its speed bonus
do
  local old, new = flight(100, 112), flight(200, 112 / 1.2, 1.2)
  leaveOut({ old, new })
  check(not old.incomplete, "an older flight stays when the newer one is shorter by its speed bonus alone")
end

-- the same time without the bonus is a route that is flown another way
do
  local old, new = flight(100, 112), flight(200, 112 / 1.2)
  leaveOut({ old, new })
  check(old.incomplete ~= nil and not new.incomplete, "an older flight is left out when the newer one is shorter without a speed bonus")
end

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
