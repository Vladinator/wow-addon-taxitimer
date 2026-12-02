-- Runs the code that reads and writes the table of core.lua that says which flight a gossip option puts the player on, on a copy of a small file.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local shim = dofile(ROOT .. "scripts/src/shared/shim.lua")
local util = dofile(ROOT .. "scripts/src/shared/util.lua")
local ctx = { shim = shim, util = util, root = ROOT:gsub("/$", "") }
local gossipDb = dofile(ROOT .. "scripts/src/analysis/gossipdb.lua")(ctx)

local function file(newline)
  local text = table.concat({
    "local before = 1",
    "",
    "\tlocal GossipToFlightDB = {",
    "\t\t[TTL.FLAVOR.mainline] = {",
    "\t\t\t[33157] = { 1209, 62, 1209, 27 }, -- Nighthaven > Rut'theran Village",
    "\t\t\t[142212] = { 2276, 2928, 2276, 2962 }, -- Dornogal > Gundargaz",
    "\t\t},",
    "\t}",
    "",
    "local after = 2",
    "",
  }, "\n")
  local path = os.tmpname()
  local f = assert(io.open(path, "wb"))
  f:write((text:gsub("\n", newline)))
  f:close()
  return path
end

local function entry(flavor, id, from, to)
  return { flavor = flavor, id = id, fromArea = 100, from = from, toArea = 100, to = to, comment = "a > b" }
end

-- what is in the table
do
  local path = file("\n")
  local known = gossipDb.read(path)
  check(known.mainline and known.mainline[33157] and known.mainline[33157][2] == 62 and known.mainline[142212][4] == 2962, "the options that are in the table are read, by the game")
  os.remove(path)
end

-- an option is written in its place, the file around the table is kept
do
  local path = file("\n")
  local written = gossipDb.write({ entry("mainline", 40000, 7, 8), entry("mainline", 200000, 9, 10) }, path)
  local text = shim.readfile(path)
  local known = gossipDb.read(path)
  check(written == 2, "two options are written")
  check(known.mainline[40000] and known.mainline[40000][2] == 7 and known.mainline[200000][4] == 10, "and they are in the table after")
  local a, b, c, d = text:find("[33157]", 1, true), text:find("[40000]", 1, true), text:find("[142212]", 1, true), text:find("[200000]", 1, true)
  check(a and b and c and d and a < b and b < c and c < d, "each is among the others by its number")
  check(text:find("local before = 1", 1, true) and text:find("local after = 2", 1, true), "what is around the table is kept")
  os.remove(path)
end

-- one that is in the table is not written again, and the file is not touched
do
  local path = file("\n")
  local before = shim.readfile(path)
  check(gossipDb.write({ entry("mainline", 33157, 1, 2) }, path) == 0, "an option that is in the table is not written")
  check(shim.readfile(path) == before, "and the file is as it was")
  os.remove(path)
end

-- a game that has none yet gets a table of its own
do
  local path = file("\n")
  check(gossipDb.write({ entry("classic", 5, 1, 2) }, path) == 1, "an option of another game is written")
  local known = gossipDb.read(path)
  check(known.classic and known.classic[5] and known.mainline[33157], "in a table of its own, and the other one is there")
  os.remove(path)
end

-- the line ends of the file are kept
do
  local path = file("\r\n")
  gossipDb.write({ entry("mainline", 40000, 7, 8) }, path)
  local text = shim.readfile(path)
  check(text:find("\r\n", 1, true) and not text:find("[^\r]\n"), "a file with CRLF line ends is still all CRLF")
  os.remove(path)
end

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
