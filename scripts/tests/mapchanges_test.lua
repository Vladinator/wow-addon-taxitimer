-- Runs the list of where flights went from one map to another on flights made up for it.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local mapChanges = dofile(ROOT .. "scripts/src/analysis/mapchanges.lua")()

-- the path goes from map 1 to map 2 between its points 1 and 2, which are `apart` yards from each other
local function flight(index, apart, flies, samples)
  local data = { client = "mainline", points = { { x = 0, y = 0, z = 0, map = 1 }, { x = apart, y = 0, z = 0, map = 2 } }, lib = { FliesBetween = function() return flies end } }
  local track = {}
  for i, s in ipairs(samples) do
    track[i] = { t = s[1], x = s[2], y = 0, map = s[3], speed = s[4] or 40 }
  end
  return { index = index, data = data, track = track, record = { points = { 1, 2 } }, routeName = function() return "a route" end }
end
local function line(analyses)
  local lines = mapChanges(analyses)
  return #lines == 2 and lines[2] or table.concat(lines, "\n")
end

-- maps that share their positions: flown on without being held up, and the library flies it
local out = line({ flight(1, 30, true, { { 0, 0, 1 }, { 0.5, 20, 2 } }), flight(2, 30, true, { { 0, 0, 1 }, { 0.5, 15, 2 } }) })
check(out:find("map 1 > 2, 2 flights: not held up, the flights were flown on and moved 15 to 20 yd", 1, true) ~= nil, "what the flights saw is listed with how many they were")
check(out:find("30 yd apart there", 1, true) ~= nil and out:find("flies from the one to the other", 1, true) ~= nil and out:find("LOOK INTO", 1, true) == nil, "with what the library does, which is right")

-- the library jumps it: something to look into
out = line({ flight(1, 30, false, { { 0, 0, 1 }, { 0.5, 20, 2 } }) })
check(out:find("LOOK INTO", 1, true) ~= nil and out:find("the library jumps", 1, true) ~= nil, "a change the flights flew on through that the library jumps is one to look into")

-- a loading screen and a jump the library jumps is right, flown through is not
out = line({ flight(1, 5000, false, { { 0, 0, 1 }, { 5, 5000, 2 } }) })
check(out:find("held up for 5.0 to 5.0 sec, the flights were set down elsewhere", 1, true) ~= nil and out:find("LOOK INTO", 1, true) == nil, "a flight that is held up and set down elsewhere is jumped")
out = line({ flight(1, 5000, true, { { 0, 0, 1 }, { 5, 5000, 2 } }) })
check(out:find("LOOK INTO", 1, true) ~= nil, "and to fly through that is one to look into")

-- held up but not moved, as where the maps are above each other: no flight can tell, so it is left as it is
out = line({ flight(1, 1000, false, { { 0, 0, 1 }, { 5, 60, 2 } }) })
check(out:find("held up for", 1, true) ~= nil and out:find("flown on", 1, true) ~= nil and out:find("LOOK INTO", 1, true) == nil, "held up without being moved is not one to look into")

-- landing on another map is not a change on the way
out = line({ flight(1, 30, true, { { 0, 0, 1 }, { 0.5, 20, 2, 0 } }) })
check(out:find("no flight went from one map to another", 1, true) ~= nil, "a flight that landed on another map did not change map on the way")

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
