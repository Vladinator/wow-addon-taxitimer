-- Runs the analysis on a few recorded flights with a sim file that lacks what they show, to see that it suggests it.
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
local function analyze(archive, sim, option)
  local command = string.format('""%s" "%sscripts/analyze.lua" "--archive=%s" "--sim=%s" %s 2>&1"', arg[-1], ROOT, archive, sim, option or "")
  local pipe = assert(io.popen(command))
  local out = pipe:read("*a")
  pipe:close()
  return out
end

-- the sim file of the game without the lines that match one of the patterns
local function simWithout(patterns)
  local text = read(ROOT .. "libs/TaxiTimerLib/sim_mainline.lua"):gsub("\r\n", "\n")
  for _, pattern in ipairs(patterns) do
    text = text:gsub(pattern, "")
  end
  local path = os.tmpname()
  write(path, text)
  return path
end

-- an archive without some of its flights (by where they are in it), the flights begin at a line of two tabs and a bracket
local function archiveWithout(archive, leaveOut)
  local text = read(archive)
  local starts = {}
  local at = text:find("\n\t\t{", 1, true)
  while at do
    starts[#starts + 1] = at
    at = text:find("\n\t\t{", at + 1, true)
  end
  local ends = text:find("\n\t},", starts[#starts], true)
  local out = { text:sub(1, starts[1] - 1) }
  for i, from in ipairs(starts) do
    if not leaveOut[i] then
      out[#out + 1] = text:sub(from, (starts[i + 1] or ends) - 1)
    end
  end
  out[#out + 1] = text:sub(ends)
  local path = os.tmpname()
  write(path, table.concat(out))
  return path
end

-- a path that is close when flown alone but off on a flight that began on it and went on gets the speeds that flight took off at
do
  local flights = ROOT .. "scripts/tests/data/passthrough_flights.lua"
  local sim = simWithout({ "\t%[6644%] = [^\n]*\n", "\t%[6650%] = [^\n]*\n" })
  local out = analyze(flights, sim)
  check(out:find("2 flights in", 1, true) ~= nil, "both flights are analyzed")
  check(out:find("add to PATH_RAMPS:    [6644] = { takeoff = { 15, 15, 25 }, landing = { 20 } }", 1, true) ~= nil, "the speeds of taking off and landing are suggested for the path")
  check(out:find("points 1 to 10 of 12 were flown", 1, true) ~= nil, "and it says how much of the path the flight flew")

  -- the flight alone is close to the speeds of the taxi map, so nothing is suggested from it
  local alone = archiveWithout(flights, { true })
  out = analyze(alone, sim)
  check(out:find("1 flights? in") ~= nil, "the flight alone is analyzed")
  check(out:find("[6644]", 1, true) == nil, "nothing is suggested for the path without the flight that went on")
  os.remove(alone)
  os.remove(sim)
end

-- one path from a taxi node that is flown slower is the path, not the mount of the taxi node, where the other paths from it are not
do
  local flights = ROOT .. "scripts/tests/data/node_or_path_flights.lua"
  local sim = simWithout({ "\t%[5360%] = [^\n]*\n" })
  local out = analyze(flights, sim)
  check(out:find("NODE_SPEEDS:    [1673]", 1, true) == nil, "no speed is suggested for a taxi node with paths that are not flown at it")
  check(out:find("add to PATH_SPEEDS:    [5360] = { [1] = 15, [2] = 30, [9] = 45, [10] = 50 }", 1, true) ~= nil, "the path gets the speeds")
  check(out:find("add to PATH_RAMPS:    [5360] = { landing = { 40, 30, 20, 15, 15 } }", 1, true) ~= nil, "and its landing")
  os.remove(sim)
end

-- a path that is flown slower on a flight that cuts corners the simulation does not: one makes up for the other, so the speeds are written with the corners
do
  local flights = ROOT .. "scripts/tests/data/hidden_corner_flights.lua"
  local sim = simWithout({ "\t%[5867%] = [^\n]*\n", "\t%[1856%] = { %-%-[^\n]*\n[^\n]*\n\t},\n", "\t\t%[1856%] = { %[1880%][^\n]*\n" })
  local out = analyze(flights, sim, "--apply")
  check(out:find("add to PATH_SPEEDS:    [5867] = ", 1, true) ~= nil, "the speeds of the path are suggested")
  check(out:find("written with the others: add to NODE_JOINS:    [1856] = { [1942] = { [1858] = { 10, 4 } } }", 1, true) ~= nil, "and the corner of the long flight is written with them")
  check(out:find("would be further off without it", 1, true) ~= nil, "as the long flight is further off without it")
  -- no flight went on from the taxi node past another, so it can be its mount too: that is said and not written
  check(out:find("add to NODE_SPEEDS:    [1880] = 35", 1, true) ~= nil and out:find("no flight from this taxi node went on past another", 1, true) ~= nil, "a speed of a taxi node that can be the speed of its paths says so")
  check(read(sim):find("\t[1880] = 35", 1, true) == nil, "and is not written")
  -- what was written is not taken out again
  out = analyze(flights, sim)
  check(out:find("the sim file already matches what was flown", 1, true) ~= nil or out:find("remove from", 1, true) == nil, "nothing that was written is taken out the next time")
  os.remove(sim)
end

-- the audit makes the entries again in a copy: it says what the flights give and leaves the sim file alone
do
  local simFile = ROOT .. "libs/TaxiTimerLib/sim_mainline.lua"
  local before = read(simFile)
  local command = string.format('""%s" "%sscripts/analyze.lua" "--archive=%sscripts/tests/data/hidden_corner_flights.lua" --audit 2>&1"', arg[-1], ROOT, ROOT)
  local pipe = assert(io.popen(command))
  local out = pipe:read("*a")
  pipe:close()
  check(out:find("made again from the 2 flights of the game", 1, true) ~= nil, "the audit runs on the flights")
  check(out:find("PATH_SPEEDS [5867] = ", 1, true) ~= nil, "an entry the two flights give another way is listed")
  check(out:find("no flight of the game flies it", 1, true) ~= nil, "and the entries none of them flies")
  check(read(simFile) == before, "the sim file is as it was")
end

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
