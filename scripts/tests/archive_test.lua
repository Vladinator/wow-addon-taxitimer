-- Runs the code that keeps the recorded flights on flights made up for it: new ones are added in the order they were flown, the ones that are kept already are not added again, and nothing that was kept is lost.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local shim = dofile(ROOT .. "scripts/src/shared/shim.lua")
local util = dofile(ROOT .. "scripts/src/shared/util.lua")
local archive = dofile(ROOT .. "scripts/src/analysis/archive.lua")({ shim = shim, util = util })

local function read(path)
  local f = io.open(path, "rb")
  local text = f and f:read("*a")
  if f then f:close() end
  return text
end

local function flight(time, route, landed)
  return { version = 1, time = time, route = route, landed = landed, area = 1, samples = { { 0, 1.5, -2.25, 0 }, { 1, 3, 4, 0 } }, name = "it's \"a\" flight" }
end

-- what the file has, as the saved variables it is shaped like
local function kept(path)
  return assert(shim.savedvariables(path)).TaxiTimerDB.flights
end

local path = os.tmpname()
os.remove(path)

-- the first flights make the file, from old to new
do
  local all, added, loose = archive.merge(path, { flight(100, { 1, 2 }, 30), flight(50, { 2, 3 }, 20) })
  check(added == 2 and loose == 0 and #all == 2, "both flights are new")
  local flights = kept(path)
  check(#flights == 2 and flights[1].time == 50 and flights[2].time == 100, "they are kept from old to new")
  check(flights[2].samples[1][3] == -2.25 and flights[2].name == "it's \"a\" flight" and flights[2].route[2] == 2, "with what was recorded of them")
end

-- a flight that is kept is not added again, one that does not say when it was flown is not kept, and the flights that were kept stay
do
  local all, added, loose = archive.merge(path, { flight(100, { 1, 2 }, 30), flight(75, { 3, 4 }, 10), { version = 1, route = { 5, 6 } }, flight(100, { 1, 2 }, 31) })
  check(added == 2 and loose == 1, "the two new flights are added, the one that is kept is not and the one without a time is not")
  check(#all == 5 and all[5].time == nil, "all of them are given back, the one that is not kept last")
  local flights = kept(path)
  check(#flights == 4 and flights[1].time == 50 and flights[2].time == 75, "the file has the new ones where they were flown")
  check(flights[3].landed == 30 and flights[4].landed == 31, "and flights of the same second in the order they came")
end

-- nothing new leaves the file as it is
do
  local before = read(path)
  local _, added = archive.merge(path, { flight(50, { 2, 3 }, 20) })
  check(added == 0 and read(path) == before, "a flight that is kept already does not change the file")
end

-- a file that can not be read is left as it is
do
  local f = assert(io.open(path, "wb"))
  f:write("not a file of flights")
  f:close()
  local all, added = archive.merge(path, { flight(10, { 1, 2 }, 5) })
  check(added == 0 and #all == 1 and read(path) == "not a file of flights", "a file that is not one of flights is not written over")
end

os.remove(path)
print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
