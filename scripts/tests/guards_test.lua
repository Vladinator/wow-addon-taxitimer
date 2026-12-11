-- Runs the guard of the analyzer on made up flights, to see that a flight that started away from its recorded route is left out.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local util = dofile(ROOT .. "scripts/src/shared/util.lua")
local guards = dofile(ROOT .. "scripts/src/analysis/guards.lua")({ util = util })

local data = { client = "forever" }

-- a flight of the route along the samples
local function flight(samples)
  local points = { { x = 0, y = 0, map = 1 }, { x = 1000, y = 0, map = 1 }, { x = 2000, y = 0, map = 1 } }
  local a = { index = 1, data = data, record = { route = { 1, 2, 3 } }, track = {}, steps = {}, noPosition = false }
  for i, s in ipairs(samples) do
    a.track[i] = { t = i, x = s[1], y = s[2], map = 1 }
    a.steps[i] = { kind = "move" }
  end
  function a.replay() return { points = points } end
  function a.sameMap(_, seen, map) return seen == map end
  function a.routeName() return "1 > 2 > 3" end
  return a
end

-- along the route from x = from to x = to
local function along(from, to)
  local samples = {}
  for x = from, to, 100 do
    samples[#samples + 1] = { x, 0 }
  end
  return samples
end

local good = flight(along(0, 2000))
check(guards.check(good) == nil, "a flight along its route is kept")

local close = flight(along(150, 2000))
check(guards.check(close) == nil, "a flight that started near the flight master is kept")

local unknown = flight(along(1500, 2000))
unknown.noPosition = true
check(guards.check(unknown) == nil, "a flight without positions is kept")

local stale = flight(along(1500, 2000))
check(guards.check(stale) ~= nil and guards.check(stale):find("started") ~= nil, "a flight that started away from its route is left out")

local list = { flight(along(0, 2000)), flight(along(1500, 2000)) }
local notes = guards.apply(list)
check(#notes == 1 and list[1].incomplete == nil and list[2].incomplete ~= nil, "apply leaves out only the bad flight")

print(failures == 0 and "ok" or failures .. " failed")
return failures
