-- Makes the db files again from the csv files of each game and compares them to the ones of the library: a db file that was not made
-- again after its csv files or the code that makes it changed, or was changed by hand, is not what the csv files give.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local function read(path)
  local f = io.open(path, "rb")
  local t = f and f:read("a"):gsub("\r\n", "\n")
  if f then f:close() end
  return t
end

local windows = package.config:sub(1, 1) == "\\"
local out = os.tmpname() .. "_db"
os.execute(string.format(windows and 'mkdir "%s"' or 'mkdir -p "%s"', out))
local pipe = assert(io.popen(string.format('""%s" "%sscripts/launcher.lua" --no-svg "--out=%s" 2>&1"', arg[-1], ROOT, out)))
pipe:read("*a")
pipe:close()

for _, game in ipairs({ "mainline", "forever", "classic", "vanilla" }) do
  local made = read(out .. "/db_" .. game .. ".lua")
  check(made ~= nil, "the db file of " .. game .. " is made from its csv files")
  check(made == read(ROOT .. "libs/TaxiTimerLib/db_" .. game .. ".lua"), "the db file of " .. game .. " is what its csv files give (run scripts/launcher.lua to make it again)")
  os.remove(out .. "/db_" .. game .. ".lua")
end
os.remove(out)

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
