-- Runs the rules of core.lua for which of the recorded flights are kept in the saved variables, and the saved variables that keep and take away flights, without the game.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local function read(path)
  local f = assert(io.open(path, "rb"))
  local t = f:read("a"):gsub("\r\n", "\n")
  f:close()
  return t
end

local text = read(ROOT .. "core.lua")

--
-- which flights are kept
--
local a = text:find("---@class RecordKeeping", 1, true)
local b = text:find("---@class Recorder", a, true)
local env = { max = math.max, abs = math.abs, ipairs = ipairs, type = type, table = table }
local Keeping = assert(load(text:sub(a, b - 1) .. "\nreturn RecordKeeping", "keeping", "t", env))()

-- a flight that took `took` seconds on an estimate of 100
local function flight(took, extra)
  local record = {
    route = { 1, 2 },
    estimate = 100,
    points = { 1, 2, 3 },
    lastGround = 0,
    firstTaxi = 0.5,
    lastTaxi = 0.5 + took,
    landed = 0.5 + took,
    samples = { { 0.5, 0, 0, 0, 1 }, { 1, 0, 0, 0, 1 } },
  }
  for k, v in pairs(extra or {}) do record[k] = v end
  return record
end

check(math.abs(Keeping.Duration(flight(100)) - 100) < 0.5, "how long a flight took is told from the times that were written down")
check(not Keeping.Worth(flight(101), {}), "a flight that took as long as the estimate says is not kept")
check(not Keeping.Worth(flight(104), {}), "nor one that is a few seconds off")
check(Keeping.Worth(flight(108), {}), "one that is more seconds off is")
check(Keeping.Worth(flight(88), {}), "also one that was shorter")
check(not Keeping.Worth(flight(103, { estimate = 100 }), {}), "a share of the estimate does not make a few seconds more")
do
  local long = flight(400, { estimate = 400 })
  check(not Keeping.Worth(flight(407, { estimate = 400 }), {}) and long ~= nil, "a long flight has to be off by more seconds, as the share of it is more")
  check(Keeping.Worth(flight(412, { estimate = 400 }), {}), "and is kept when it is")
end

-- a flight that changes map has the loading in it
do
  local across = { samples = { { 0.5, 0, 0, 0, 1 }, { 1, 0, 0, 0, 2 } } }
  check(not Keeping.Worth(flight(108, across), {}), "a flight that changed map has to be off by more")
  check(Keeping.Worth(flight(120, across), {}), "and is kept when it is")
end

-- stops that were asked for are kept, the flights the estimate does not know are
check(Keeping.Worth(flight(100, { early = 40 }), {}), "a stop that was asked for is kept even when the flight took as long as the estimate says")
check(Keeping.Worth(flight(100, { estimate = 0 }), {}), "a flight the estimate does not know is kept")
check(Keeping.Worth(flight(100, { points = {} }), {}), "also when it has no points")

-- the same route does not fill it
do
  local kept = {}
  for i = 1, 3 do kept[i] = flight(110) end
  check(not Keeping.Worth(flight(110), kept), "the same route is only kept a few times")
  check(Keeping.Worth(flight(110, { route = { 3, 4 } }), kept), "another route is not held back by it")
  check(Keeping.Worth(flight(100, { early = 40 }), kept), "stops that were asked for have room too")
  for i = 4, 6 do kept[i] = flight(100, { early = 40 }) end
  check(not Keeping.Worth(flight(100, { early = 40 }), kept), "but only so many")
end

--
-- the saved variables
--
do
  local sv = text:find("---@class SV\nlocal SV do", 1, true)
  local stop = text:find("---@class Visualization", sv, true)
  -- the game has `table.wipe`, which empties a table and keeps it
  local gameTable = setmetatable({ wipe = function(list) for key in pairs(list) do list[key] = nil end end }, { __index = table })
  local world = { type = type, pairs = pairs, setmetatable = setmetatable, rawget = rawget, table = gameTable, TaxiTimerDB = nil }
  setmetatable(world, { __newindex = function(t, k, v) rawset(t, k, v) end })
  local SV = assert(load(text:sub(sv, stop - 1) .. "\nreturn SV", "sv", "t", world))()
  SV:Init()
  check(SV:GetOption("collect") == true, "keeping flights for analysis is on from the start")
  check(SV:GetOption("record") == false, "recording everything is not")
  SV:AddFlight({ route = { 1, 2 } })
  SV:AddFlight({ route = { 3, 4 } })
  SV:AddGossipFlight({ npcID = 1 }, 30)
  local flights, gossip = SV:CountRecords()
  check(flights == 2 and gossip == 1, "what is kept is counted")
  flights, gossip = SV:WipeRecords()
  check(flights == 2 and gossip == 1, "taking it away says how much there was")
  local after, afterGossip = SV:CountRecords()
  check(after == 0 and afterGossip == 0 and type(world.TaxiTimerDB.flights) == "table", "and leaves empty lists")
  check(world.TaxiTimerDB.options ~= nil, "the options are left as they were")
  SV:AddFlight({ route = { 5, 6 } })
  check((SV:CountRecords()) == 1, "flights can be kept again after")
end

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
