-- Writes some of the recorded flights to a file of their own, for a test to run the analysis on (`scripts/tests/data`).
-- The flights are copied as they are in the recordings, by where they are in them (the number the analysis shows for a flight).
-- usage: lua scripts/fixture.lua OUT.lua N,N,... "What the flights are, for the first line of the file"

local out, list, what = arg[1], arg[2], arg[3]
if not out or not list or not what then
	io.stderr:write('usage: lua scripts/fixture.lua OUT.lua N,N,... "What the flights are"\n')
	os.exit(1)
end

local dir = (arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
local file = assert(io.open(dir .. "/data/recordings.lua", "rb"))
local text = file:read("*a")
file:close()
local newline = text:find("\r\n", 1, true) and "\r\n" or "\n"
text = text:gsub("\r\n", "\n")

-- the flights begin at a line of two tabs and a bracket
local starts = {} ---@type number[]
local at = text:find("\n\t\t{", 1, true)
while at do
	starts[#starts + 1] = at
	at = text:find("\n\t\t{", at + 1, true)
end
local ends = assert(text:find("\n\t},", starts[#starts], true))

local parts = { "-- " .. what .. "\n\nTaxiTimerDB = {\n\t[\"flights\"] = {" }
for number in list:gmatch("%d+") do
	local index = assert(tonumber(number))
	local from = starts[index]
	if not from then
		io.stderr:write(string.format("there is no flight %d in the recordings (%d flights)\n", index, #starts))
		os.exit(1)
	end
	parts[#parts + 1] = text:sub(from, (starts[index + 1] or ends) - 1)
end
parts[#parts + 1] = text:sub(ends)

file = assert(io.open(out, "wb"))
file:write((table.concat(parts):gsub("\n", newline)))
file:close()
print(string.format("%d flights written to %s", #parts - 2, out))
