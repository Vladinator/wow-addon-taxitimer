-- Runs the progress of the flight of core.lua (where we are in the flight and what a stop that was asked for does to the bar) without the game, as it makes no game calls.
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
local a = text:find("local TAKEOFF_LAG", 1, true)
local b = text:find("-- MARK: Widgets", a, true)
local env = { min = math.min, max = math.max, setmetatable = setmetatable }
local newProgress = assert(load(text:sub(a, b - 1) .. "\nreturn progress", "progress", "t", env))

-- a flight of three taxi nodes passed and a destination, where the third is flown past so landing at it is later than the notch
local function flight()
  local progress = newProgress()
  progress:Start({ duration = 300 })
  progress.checkpoints = {
    { time = 0, landTime = 0 },
    { time = 50, landTime = 60 },
    { time = 120, landTime = 120 },
    { time = 200, landTime = 230 },
    { time = 300, landTime = 300 },
  }
  progress.startTime, progress.positioned, progress.elapsed, progress.elapsedAt = 0, true, 10, 0
  return progress
end

-- a stop lands at the taxi node when the flight lands there, not where the notch is
do
  local progress = flight()
  progress:SetStop(2)
  check(progress.stopAt == 60 and progress.stopIndex == 2, "a stop is for when the flight lands at the taxi node")
end

-- a stop that is still on its way is kept
do
  local progress = flight()
  progress:SetStop(2)
  progress.elapsed = 62
  local _, missed = progress:Advance(0)
  check(not missed and progress.stopIndex == 2, "a stop that is a few seconds late is kept")
end

-- a stop that was too late for the taxi node lands at the next one
do
  local progress = flight()
  progress:SetStop(2)
  progress.elapsed = 70
  local _, missed = progress:Advance(0)
  check(missed, "a stop that came too late is missed")
  check(progress.stopIndex == 3 and progress.stopAt == 120, "and it is for the next taxi node")
  progress.elapsed = 130
  progress:Advance(0)
  check(progress.stopIndex == 4 and progress.stopAt == 230, "and the one after that, if that is missed too")
end

-- one that was too late for the last taxi node before the destination goes on to the destination
do
  local progress = flight()
  progress:SetStop(4)
  progress.elapsed = 240
  local _, missed = progress:Advance(0)
  check(missed and progress.stopAt == nil and progress.stopIndex == nil, "the flight goes on as it was when it lands at the destination anyway")
end

-- a loading screen is left out of the clock, as if it never happened
do
  local progress = flight()
  progress.endTime = 290
  progress:Shift(20, 7)
  check(progress:Clock(27) == 20, "the clock does not count the loading screen")
  check(progress.elapsedAt == 7 and progress.endTime == 297, "the time left moves on by it")
end

-- what was set after the loading screen began is already right
do
  local progress = flight()
  progress.elapsedAt = 25
  progress:Shift(20, 7)
  check(progress.elapsedAt == 25 and progress:Clock(27) == 20, "a position from after the loading screen stays")
end

-- the taxi nodes that are only passed (a tunnel between two layers of the map) are not on the bar
do
  local progress = newProgress()
  env.TTL = {
    GetFlightCheckpoints = function()
      return { { time = 0 }, { time = 50, transit = true }, { time = 120 }, { time = 300 } }
    end,
  }
  progress:Start({ duration = 300 })
  local checkpoints = progress:GetCheckpoints()
  check(#checkpoints == 3 and checkpoints[2].time == 120, "the bar leaves out the taxi nodes that are only passed")
  check(progress:NextStop() == 2, "so a stop is for the next one that can be landed at")
end

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
