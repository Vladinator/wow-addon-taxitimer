-- Generates the db file of each game from `data/csv_<game>`, and an svg file per map; see `scripts/README.md`.

local scriptPath = arg and arg[0] or "scripts/launcher.lua"
local scriptDir = scriptPath:match("^(.*)[/\\][^/\\]*$") or "."
local addonDir = scriptDir:match("^(.*)[/\\][^/\\]*$") or (scriptDir == "." and ".." or ".")
local libDir = addonDir .. "/libs/TaxiTimerLib"
local dataDir = scriptDir .. "/data" -- csv files in, svg files out

-- the db files are only used with this version of the library
local libMinor ---@type number?
do
	local file = io.open(libDir .. "/TaxiTimerLib.lua", "rb")
	local text = file and file:read("*a") or ""
	if file then
		file:close()
	end
	libMinor = tonumber(text:match('local MAJOR, MINOR = "[^"]+", (%d+)'))
	if not libMinor then
		io.stderr:write("could not read the MINOR of the library in ", libDir, "/TaxiTimerLib.lua, the db files are written for 1\n")
	end
end

local taxiparser = dofile(scriptDir .. "/src/taxiparser.lua") ---@type TaxiParserModule

local clients = {} ---@type string[]
local svg = true
local outDir ---@type string?
for _, option in ipairs(arg or {}) do
	if option == "--no-svg" then
		svg = false
	elseif option:match("^--out=.+$") then
		outDir = option:match("^--out=(.+)$")
	elseif option:sub(1, 2) ~= "--" then
		clients[#clients + 1] = option
	else
		io.stderr:write("unknown option ", option, "\n")
		os.exit(1)
	end
end
if #clients == 0 then
	local shim = dofile(scriptDir .. "/src/shared/shim.lua") ---@type Shim
	local flavors, err = shim.flavors(addonDir)
	if not flavors then
		io.stderr:write("could not read the games of the library: ", tostring(err), "\n")
		os.exit(1)
	end
	clients = flavors
end

---lua can't make a folder, so the system is asked.
---@param path string
local function ensureDir(path)
	local probe = path .. "/.probe"
	local file = io.open(probe, "wb")
	if file then
		file:close()
		os.remove(probe)
		return
	end
	if package.config:sub(1, 1) == "\\" then
		os.execute('mkdir "' .. (path:gsub("/", "\\")) .. '" >nul 2>nul')
	else
		os.execute('mkdir -p "' .. path .. '" 2>/dev/null')
	end
end

for _, client in ipairs(clients) do
	local csvPath = dataDir .. "/csv_" .. client
	local svgPath = (outDir or dataDir) .. "/svg_" .. client
	local dbPath = (outDir or libDir) .. "/db_" .. client .. ".lua"

	if taxiparser.exists(csvPath) then
		if outDir then
			ensureDir(outDir)
		end
		local parser = taxiparser.new(client, csvPath)
		parser:read()
		parser:write(dbPath, libMinor)

		if svg then
			ensureDir(svgPath)
			for _, map in ipairs(parser:getMaps()) do
				parser:writeSvg(svgPath .. "/db_" .. map .. ".svg", map)
			end
		end
	end
end
