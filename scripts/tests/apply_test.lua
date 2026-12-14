-- Applies suggested changes to a copy of a small sim file, which must still load.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local shim = dofile(ROOT .. "scripts/src/shared/shim.lua")
local util = dofile(ROOT .. "scripts/src/shared/util.lua")
local ctx = { shim = shim, util = util, dir = ROOT .. "scripts", dataDir = ROOT .. "scripts/data", root = ROOT }
local apply = dofile(ROOT .. "scripts/src/analysis/apply.lua")(ctx)

local function names(id)
  return "node" .. id
end

-- a sim file with the tables the changes go into
local function write(path, stops)
  local f = assert(io.open(path, "wb"))
  f:write("local sim = {}\n\nsim.NODE_JOINS = {\n}\n\nsim.NODE_STOPS = {\n" .. (stops or "") .. "}\n\nreturn sim\n")
  f:close()
end

local function data(joins, stops)
  return { lib = { Sim = { NODE_JOINS = joins or {}, NODE_STOPS = stops or {} } }, nodeName = names }
end

local path = os.tmpname()

-- a stop for one way of going on from a taxi node
do
  write(path)
  local count = apply(path, { "add to NODE_STOPS:    [2084] = { [2060] = { [2102] = 10 } }, -- Norwington (2 flights)" }, data())
  check(count == 1, "one stop is written")
  local sim = dofile(path)
  check(sim.NODE_STOPS[2084] and sim.NODE_STOPS[2084][2060] and sim.NODE_STOPS[2084][2060][2102] == 10, "it is for the way it was suggested for")
end

-- a stop for every taxi node it goes on to keeps the stops of other taxi nodes
do
  write(path, "\t[2084] = { [5] = { [6] = 3 } },\n")
  local current = { [2084] = { [5] = { [6] = 3 } } }
  local count = apply(path, { "add to NODE_STOPS:    [2084] = { [2060] = 10 }, -- Norwington, flying from Hatherford to any taxi node (2 of the ways of going on agree)" }, data(nil, current))
  check(count == 1, "a stop for every taxi node is written")
  local sim = dofile(path)
  check(sim.NODE_STOPS[2084][2060] == 10, "it is a number for the taxi node it arrives from")
  check(type(sim.NODE_STOPS[2084][5]) == "table" and sim.NODE_STOPS[2084][5][6] == 3, "the stop that was there stays")
end

-- the same again does not change what is written
do
  local before = io.open(path, "rb"):read("a")
  apply(path, { "add to NODE_STOPS:    [2084] = { [2060] = 10 }, -- again" }, data(nil, { [2084] = { [5] = { [6] = 3 }, [2060] = 10 } }))
  local after = io.open(path, "rb"):read("a")
  check(before == after, "writing the same stop again leaves the file as it was")
end

-- two writes to one table without reloading both stay: what is there is read from the file
do
  write(path)
  local same = data()
  apply(path, { "add to NODE_STOPS:    [1] = { [2] = { [3] = 4 } }, -- the first" }, same)
  apply(path, { "add to NODE_STOPS:    [5] = { [6] = { [7] = 8 } }, -- the second" }, same)
  local sim = dofile(path)
  check(sim.NODE_STOPS[1] and sim.NODE_STOPS[1][2][3] == 4 and sim.NODE_STOPS[5] and sim.NODE_STOPS[5][6][7] == 8, "the first write is still there after the second")
end

-- a line that would leave the sim file unable to load is not written: its game would drop out of every check
do
  local f = assert(io.open(path, "wb"))
  f:write("local sim = {}\n\nsim.MAP_AREAS = {\n}\n\nreturn sim\n")
  f:close()
  local before = io.open(path, "rb"):read("a")
  local count, held = apply(path, { "add to MAP_AREAS:    [1] = 10, (a note that is no comment)" }, data())
  check(count == 0 and #held == 1 and io.open(path, "rb"):read("a") == before, "a change that breaks the file is held back and the file is as it was")
  count = apply(path, { "add to MAP_AREAS:    [1] = 10, -- a map (a note)" }, data())
  check(count == 1 and dofile(path).MAP_AREAS[1] == 10, "the same with its comment is written")
end

os.remove(path)
print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
