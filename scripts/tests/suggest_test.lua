-- Runs the analysis on two recorded flights with a sim file that lacks the speeds of the path they share, to see that it suggests them:
-- a path that is close when flown alone but off when passed through gets the speeds of the flight alone.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local function read(path)
  local f = assert(io.open(path, "rb"))
  local text = f:read("*a")
  f:close()
  return text
end

local function write(path, text)
  local f = assert(io.open(path, "wb"))
  f:write(text)
  f:close()
end

-- what the analysis prints for the flights of an archive, with a sim file
local function analyze(archive, sim)
  local command = string.format('""%s" "%sscripts/analyze.lua" "--archive=%s" "--sim=%s" 2>&1"', arg[-1], ROOT, archive, sim)
  local pipe = assert(io.popen(command))
  local out = pipe:read("*a")
  pipe:close()
  return out
end

local FLIGHTS = ROOT .. "scripts/tests/data/passthrough_flights.lua"
local SUGGESTED = "add to PATH_SPEEDS:    [6644] = { [1] = 15, [3] = 25, [4] = 40, [11] = 20 }"

-- the sim file of the game without the speeds of the two paths of the flights
local sim = os.tmpname()
write(sim, (read(ROOT .. "libs/TaxiTimerLib/sim_mainline.lua"):gsub("\t%[6644%] = [^\n]*\n", ""):gsub("\t%[6650%] = [^\n]*\n", "")))

-- the flight alone and the flight that passed through
do
  local out = analyze(FLIGHTS, sim)
  check(out:find("2 flights in", 1, true) ~= nil, "both flights are analyzed")
  check(out:find(SUGGESTED, 1, true) ~= nil, "the speeds of the flight alone are suggested for the path")
  check(out:find("that passed through it is further off", 1, true) ~= nil, "and it says the flight that passed through is why")
end

-- the flight alone is close to the speeds of the taxi map, so nothing is suggested from it
do
  local text = read(FLIGHTS)
  -- the flights begin at a line of two tabs and a bracket, the first one is taken out
  local first = assert(text:find("\n\t\t{", 1, true))
  local second = assert(text:find("\n\t\t{", first + 1, true))
  local alone = os.tmpname()
  write(alone, text:sub(1, first - 1) .. text:sub(second))
  local out = analyze(alone, sim)
  check(out:find("1 flights? in") ~= nil, "the flight alone is analyzed")
  check(out:find("PATH_SPEEDS:    [6644]", 1, true) == nil, "nothing is suggested for the path without a flight that passed through")
  os.remove(alone)
end

os.remove(sim)

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
