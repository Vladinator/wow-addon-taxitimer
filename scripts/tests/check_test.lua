-- Runs the check against the baseline for one game only: the baseline keeps what it has for the other games, and a game that is none is refused.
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

local function analyze(options)
  local pipe = assert(io.popen(string.format('""%s" "%sscripts/analyze.lua" %s 2>&1"', arg[-1], ROOT, options)))
  local out = pipe:read("*a")
  pipe:close()
  return out
end

-- how many flights a baseline has
local function count(text)
  local flights = text:match("TaxiTimerBaseline = {(.-)\n}")
  return select(2, flights:gsub("\n\t%[", ""))
end

local baseline = read(ROOT .. "scripts/data/baseline.lua")
local copy = os.tmpname()
local f = assert(io.open(copy, "wb"))
f:write(baseline)
f:close()

analyze(string.format('--update-baseline --only=vanilla "--baseline=%s"', copy))
check(count(read(copy)) == count(baseline), "the baseline made again for one game still has the flights of the others")

local out = analyze(string.format('--check --only=Vanilla "--baseline=%s"', copy))
check(out:find("is not a game", 1, true) ~= nil, "a game that is none is refused")
os.remove(copy)

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
