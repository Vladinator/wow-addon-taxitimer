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

-- a path gets the speeds it is flown at taking off and landing, from a flight of it alone as well as with one that went on
do
  local flights = ROOT .. "scripts/tests/data/passthrough_flights.lua"
  local sim = simWithout({ "\t%[6644%] = [^\n]*\n", "\t%[6650%] = [^\n]*\n" })
  local out = analyze(flights, sim)
  check(out:find("2 flights in", 1, true) ~= nil, "both flights are analyzed")
  check(out:find("add to PATH_RAMPS:    [6644] = { takeoff = { 15, 15, 25 }, landing = { 20 } }", 1, true) ~= nil, "the speeds of taking off and landing are suggested for the path")

  -- one flight of the path alone is enough to tell
  local alone = archiveWithout(flights, { true })
  out = analyze(alone, sim)
  check(out:find("1 flights? in") ~= nil, "the flight alone is analyzed")
  check(out:find("add to PATH_RAMPS:    [6644] = { takeoff = { 15, 15, 25 }, landing = { 20 } }", 1, true) ~= nil, "the same is suggested without the flight that went on")
  os.remove(alone)
  os.remove(sim)
end

-- one path from a taxi node that is flown slower is the path, not the mount of the taxi node, where the other paths from it are not
do
  local flights = ROOT .. "scripts/tests/data/node_or_path_flights.lua"
  local sim = simWithout({ "\t%[5360%] = [^\n]*\n" })
  local out = analyze(flights, sim)
  check(out:find("NODE_SPEEDS:    [1673]", 1, true) == nil, "no speed is suggested for a taxi node with paths that are not flown at it")
  check(out:find("add to PATH_SPEEDS:    [5360] = { [1] = 30, [9] = 45, [10] = 50, [11] = 40, [12] = 30 }", 1, true) ~= nil, "the path gets the speeds")
  check(out:find("add to PATH_RAMPS:    [5360] = { takeoff = { 15 }, landing = { 20, 15, 15 } }", 1, true) ~= nil, "and its taking off and landing, up to and from the speed most of it is flown at")
  os.remove(sim)
end

-- a path that is flown slower on a flight that cuts corners the simulation does not: one makes up for the other, so the speeds and the corners are both written, each from one flight
do
  local flights = ROOT .. "scripts/tests/data/hidden_corner_flights.lua"
  local sim = simWithout({ "\t%[5867%] = [^\n]*\n", "\t%[1856%] = { %-%-[^\n]*\n[^\n]*\n\t},\n", "\t\t%[1856%] = { %[1880%][^\n]*\n" })
  local out = analyze(flights, sim, "--apply")
  check(out:find("add to PATH_SPEEDS:    [5867] = ", 1, true) ~= nil, "the speeds of the path are suggested")
  check(out:find("add to NODE_JOINS:    [1856] = { [1942] = { [1858] = { 9, 4 } } }", 1, true) ~= nil, "and the corner of the long flight")
  check(read(sim):find("[1942] = { [1858] = { 9, 4 } }", 1, true) ~= nil, "which is written from the one flight that flew it")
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
  check(out:find("fit by fit, the entries that differ and change the same paths taken together", 1, true) ~= nil, "and compares what differs fit by fit")
  check(out:find("PATH_SPEEDS [5867] = ", 1, true) ~= nil, "an entry the two flights give another way is listed")
  check(out:find("no flight of the game flies it", 1, true) ~= nil, "and the entries none of them flies")
  check(out:find("more are made as good when taken out on their own", 1, true) ~= nil and out:find("taken out on its own, 1 flight is further off with what is made of it", 1, true) ~= nil, "a fit that differs is also made again on its own, with the rest of the sim file in place")
  check(read(simFile) == before, "the sim file is as it was")
end

-- the routine: the changes, the check against the baseline, the audit and what is left, in one run
do
  local flights = ROOT .. "scripts/tests/data/hidden_corner_flights.lua"
  local sim = simWithout({ "\t%[5867%] = [^\n]*\n" })
  local baseline = os.tmpname()
  analyze(flights, sim, '--update-baseline "--baseline=' .. baseline .. '"')
  local out = analyze(flights, sim, '--routine "--baseline=' .. baseline .. '"')
  check(out:find("Against the baseline", 1, true) ~= nil and out:find("made again from the 2 flights of the game", 1, true) ~= nil, "the check and the audit are run after the changes")
  check(out:find("no flight is further off than it was, and the baseline is what the simulation does now", 1, true) ~= nil, "the baseline is kept when nothing is worse")
  check(out:find("Flights that would settle something for mainline", 1, true) ~= nil, "and what is left is listed at the end")
  os.remove(sim)
  os.remove(baseline)
end

-- a flight that flies the rest slower once it has flown on from a path gives that path its share, and no other path one
do
  local flights = ROOT .. "scripts/tests/data/share_flights.lua"
  local sim = simWithout({ "\t%[9761%] = 0%.8,[^\n]*\n" })
  local out = analyze(flights, sim)
  check(out:find("7 flights in", 1, true) ~= nil, "the seven flights are analyzed")
  check(out:find("NODE_SPEEDS:    [2928]", 1, true) == nil, "it is not the mount of the taxi node, as another flight from it is not slower")
  check(out:find("add to PATH_SHARES:    [9761] = 0.8,", 1, true) ~= nil, "the path the flight flew on from gets the share")
  local _, lines = out:gsub("\n%s+add to PATH_SHARES:", "")
  check(lines == 1, "and the paths after it get none")
  os.remove(sim)

  -- a sim file that has it is left as it is
  sim = simWithout({})
  out = analyze(flights, sim)
  check(out:find("PATH_SHARES:", 1, true) == nil, "nothing is suggested where the sim file has the share")
  os.remove(sim)

  -- the flight was loading another map at a point of the path in, and is still seen to leave it further on
  sim = simWithout({ "\t\t%[2928%] = { %[2950%] = { 21, 4 } },[^\n]*\n" })
  out = analyze(flights, sim)
  check(out:find("add to NODE_JOINS:    [2962] = { [2928] = { [2950] = { 21, 4 } } }", 1, true) ~= nil, "the corner is seen past the points the flight was loading at")
  os.remove(sim)
end

-- where the way in and the way out of a taxi node are close, the seconds of a flight are on the path it was on
do
  local flights = ROOT .. "scripts/tests/data/corner_flights.lua"
  local sim = simWithout({})
  for flight, what in pairs({ "a flight that cut the corner is on the way out when it is there", "a flight that flew all of the corner is not put on the way out early" }) do
    local out = analyze(flights, sim, "--no-suggest --flight=" .. flight)
    local paths, worst = 0, 0
    for seconds in out:gmatch("path %d+ took ([+-][%d.]+) sec against") do
      paths, worst = paths + 1, math.max(worst, math.abs(tonumber(seconds)))
    end
    check(paths >= 2 and worst < 2, what)
  end
  os.remove(sim)
end

-- a slow start that a flight through the taxi node flies too is of the path, not of taking off, also where the flight alone has it as the sim file does
do
  local flights = ROOT .. "scripts/tests/data/slow_start_flights.lua"
  local sim = simWithout({ "\t%[5063%] = [^\n]*\n" })
  write(sim, (read(sim):gsub("(sim%.PATH_RAMPS = {\n)", "%1\t[5063] = { takeoff = { 15, 25, 30, 40 }, landing = { 40, 30 } },\n", 1)))
  local out = analyze(flights, sim)
  check(out:find("add to PATH_SPEEDS:    [5063] = { [1] = 30, [4] = 40, [5] = 50 }", 1, true) ~= nil, "the points of the slow start the flight through flew are suggested as speeds of the path")
  check(out:find("change in PATH_RAMPS:    [5063] = { takeoff = { 15, 25 }, landing = { 40, 30 } }", 1, true) ~= nil, "and taken out of the speeds of taking off, which keep the points it did not fly")
  os.remove(sim)
end

-- a flight that flew the first part of a path gives the speeds of the points it flew, not only how it takes off
do
  local flights = ROOT .. "scripts/tests/data/slow_start_flights.lua"
  local sim = simWithout({ "\t%[4280%] = [^\n]*\n" })
  local out = analyze(flights, sim)
  check(out:find("add to PATH_SPEEDS:    [4280] = { [1] = 40, [4] = 50, [5] = 40 }", 1, true) ~= nil, "the speeds of the part of the path that was flown are suggested")
  check(out:find("add to PATH_RAMPS:    [4280] = { takeoff = { 30, 30 } }", 1, true) ~= nil, "with the slow start of it as taking off")
  os.remove(sim)
end

-- a taxi map whose flights fly speeds between the ones to the nearest 5 gets those, and a path that nets out against the speed of the taxi map is still given its speeds
do
  local flights = ROOT .. "scripts/tests/data/share_flights.lua"
  local sim = simWithout({ "\t%[9764%] = [^\n]*\n" })
  local out = analyze(flights, sim)
  check(out:find("add to PATH_SPEEDS:    [9764] = { [10] = 62.5, [13] = 50 }", 1, true) ~= nil, "a speed a quarter over one to the nearest 5 is suggested as it is")
  check(out:find("add to PATH_RAMPS:    [9764] = { takeoff = { 18.75, 37.5 }", 1, true) ~= nil, "and the speeds of taking off")
  os.remove(sim)
end

-- a slow end that a flight flying on does not fly is of landing, and the slow start is of taking off only up to the point a flight from another way flies slow too
do
  local flights = ROOT .. "scripts/tests/data/landing_end_flights.lua"
  local sim = simWithout({ "\t%[4447%] = [^\n]*\n" })
  write(sim, (read(sim):gsub("(sim%.PATH_SPEEDS = {\n)", "%1\t[4447] = { [1] = 30, [3] = 40, [4] = 50, [8] = 40, [9] = 30 },\n", 1)))
  local out = analyze(flights, sim)
  check(out:find("PATH_SPEEDS:    [4447] = { [1] = 40, [4] = 50 }", 1, true) ~= nil, "the slow end is taken out of the speeds of the path")
  check(out:find("add to PATH_RAMPS:    [4447] = { takeoff = { 30, 30 }, landing = { 40, 30 } }", 1, true) ~= nil, "and is of landing, with the first points of the slow start of taking off")
  check(out:find("left out: ", 1, true) == nil or out:find("left out: [^\n]*%[4447%]") == nil, "and it is written though the flight that flew on is a little further off as a whole")
  os.remove(sim)
end

-- a flight that cut the corner onto a path and passed one of its first points on the way is seen to fly the path to where it left it
do
  local flights = ROOT .. "scripts/tests/data/cut_onto_flights.lua"
  local sim = simWithout({ "\t\t%[2102%] = { %[2138%] = [^\n]*\n", "\t\t%[2137%] = { %[2089%] = [^\n]*\n" })
  local out = analyze(flights, sim)
  check(out:find("add to NODE_JOINS:    [2137] = { [2102] = { [2138] = { 18, 6 } } }", 1, true) ~= nil, "the path arriving is flown to its end, not to the point that was passed on the way onto it")
  check(out:find("add to NODE_JOINS:    [2138] = { [2137] = { [2089] = { 9, 6 } } }", 1, true) ~= nil, "and so is the next one, to where the flight left it")
  os.remove(sim)
end

-- a path every flight flies slow is slow by itself, however the flights got to it: it gets speeds, and the path before it no share
do
  local flights = ROOT .. "scripts/tests/data/tunnel_flights.lua"
  local sim = simWithout({ "\t%[9382%] = [^\n]*\n" })
  local out = analyze(flights, sim)
  check(out:find("add to PATH_SPEEDS:    [9382] = { [3] = 25 }", 1, true) ~= nil, "the speed all of the flights flew the path at is suggested for it")
  check(out:find("PATH_SHARES:    [9060]", 1, true) == nil and out:find("PATH_SHARES:    [9381]", 1, true) == nil, "and no share for the paths the flights came to it from")
  check(out:find("left out: add to PATH_SPEEDS:    [9382]", 1, true) == nil, "so the speeds are not left out for a share")
  os.remove(sim)
end

-- a taxi node that is flown past on all of both paths gets that as its corner, and one where the flight only came near the last points gets it without them
do
  local flights = ROOT .. "scripts/tests/data/whole_corner_flights.lua"
  local sim = simWithout({ "\t\t%[166%] = { %[597%] = [^\n]*\n" })
  write(sim, (read(sim):gsub("(\t\t%[1879%] = { )%[1615%] = { 7, 3 }, ", "%1", 1)))
  local out = analyze(flights, sim)
  check(out:find("add to NODE_JOINS:    [594] = { [166] = { [597] = { 30, 1 } } }", 1, true) ~= nil, "all of both paths is suggested where the flights flew it")
  check(out:find("add to NODE_JOINS:    [1858] = { [1879] = { [1615] = { 7, 3 } } }", 1, true) ~= nil, "and the corner without the points the flights only came near")
  os.remove(sim)
end

-- the take off of a path and the corner at its end that make up for each other: each alone leaves the flights further off, so the path is judged with the corner as it was flown
do
  local flights = ROOT .. "scripts/tests/data/joint_flights.lua"
  local sim = simWithout({ "\t%[6836%] = [^\n]*\n", "\t\t%[2086%] = { %[2097%] = [^\n]*\n" })
  local out = analyze(flights, sim)
  check(out:find("add to PATH_RAMPS:    [6836] = { takeoff = { 20, 20, 30 }, landing = { 25, 15 } }", 1, true) ~= nil, "the take off and landing of the path are suggested")
  check(out:find("add to NODE_JOINS:    [2101] = { [2086] = { [2097] = { 5, 4 } } }", 1, true) ~= nil, "and the corner with them")
  os.remove(sim)
end

-- an isolated network two routes are recorded of gets entries of its own where its flights are closer with them than with those of its taxi map, one route is not enough to tell
do
  local flights = ROOT .. "scripts/tests/data/network_flights.lua"
  local sim = simWithout({ "\t%[1838%] = [^\n]*\n" })
  local out = analyze(flights, sim)
  check(out:find("add to NETWORK_SPEEDS:    [1838] = 50, -- Thorim's Peak", 1, true) ~= nil, "the network gets a speed, which makes the library fly it by its own entries")
  check(out:find("AREA_RAMPS", 1, true) == nil and out:find("add to PATH_RAMPS", 1, true) == nil, "and neither its taxi map nor its paths get what is of the network")
  local one = archiveWithout(flights, { [2] = true, [3] = true, [4] = true })
  out = analyze(one, sim)
  check(out:find("NETWORK_SPEEDS", 1, true) == nil, "a network one route is recorded of is left to its taxi map")
  os.remove(one)
  os.remove(sim)
end

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
