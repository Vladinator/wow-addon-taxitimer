-- Compares the csv files of the taxi data with the newest of the dbc archive, and writes them with --apply.
-- Needs curl. Run launcher.lua after, to make the db files from them.

local scriptPath = arg and arg[0] or "scripts/update_csv.lua"
local scriptDir = scriptPath:match("^(.*)[/\\][^/\\]*$") or "."
local dataDir = scriptDir .. "/data"
local update = dofile(scriptDir .. "/src/csvupdate.lua")(scriptDir) ---@type CsvUpdate

local ARCHIVE = "Vladinator/wow-dbc-archive"
local BRANCHES = { mainline = "wow_latest", forever = "wow_forever_latest", classic = "wow_classic_latest", vanilla = "wow_classic_era_latest" }
local FILES = { "taxinodes", "taxipath", "taxipathnode" }
local MAX_DIFFERENT = 0.2 -- share of rows that may differ: more is likely another game's files

local apply, games = false, {} ---@type boolean, string[]
for _, option in ipairs(arg or {}) do
	if option == "--apply" then
		apply = true
	elseif BRANCHES[option] then
		games[#games + 1] = option
	else
		io.stderr:write("usage: lua scripts/update_csv.lua [--apply] [mainline] [forever] [classic] [vanilla]\n")
		os.exit(1)
	end
end
if #games == 0 then
	games = { "mainline", "forever", "classic", "vanilla" }
end

---@param url string
---@return string? text
local function download(url)
	local path = os.tmpname()
	os.execute(string.format('curl -sfL -o "%s" "%s"', path, url)) -- -f: nothing is written on an error
	local file = io.open(path, "rb")
	local text = file and file:read("*a") or nil
	if file then
		file:close()
	end
	os.remove(path)
	return text ~= "" and text or nil
end

---@param path string
---@return string?
local function readFile(path)
	local file = io.open(path, "rb")
	local text = file and file:read("*a") or nil
	if file then
		file:close()
	end
	return text
end

local failed = false
for _, game in ipairs(games) do
	local branch = BRANCHES[game]
	local commit = download(string.format("https://api.github.com/repos/%s/commits/release/%s", ARCHIVE, branch)) or ""
	print(string.format("%s: %s (%s)", game, branch, commit:match('"message":%s*"([^"\\]*)') or "build unknown"))
	local merged = {} ---@type table<string, string>
	local ok = true
	for _, name in ipairs(FILES) do
		local path = string.format("%s/csv_%s/%s.csv", dataDir, game, name)
		local ours = readFile(path)
		local theirs = download(string.format("https://raw.githubusercontent.com/%s/release/%s/%s.csv", ARCHIVE, branch, name))
		local text, stats ---@type string?, CsvUpdateStats|string
		if not ours or not theirs then
			stats = ours and "it could not be downloaded" or "we have no such file"
		else
			text, stats = update.merge(ours, theirs)
		end
		if type(stats) == "string" or not text then
			print(string.format("  %s: not compared, %s", name, tostring(stats)))
			ok = false
		else
			local different = stats.added + stats.removed + stats.changed
			local total = stats.same + stats.removed + stats.added + stats.changed
			print(string.format("  %s: %d new, %d gone, %d changed, %d the same", name, stats.added, stats.removed, stats.changed, stats.same))
			if total > 0 and different / total > MAX_DIFFERENT then
				print(string.format("  %s: more than %d%% of the rows differ, so it is likely not the files of %s", name, MAX_DIFFERENT * 100, game))
				ok = false
			elseif different > 0 then
				merged[path] = text
			end
		end
	end
	failed = failed or not ok
	if not ok then
		print("  nothing is written for " .. game)
	elseif not next(merged) then
		print("  up to date")
	elseif apply then
		for path, text in pairs(merged) do
			local file = assert(io.open(path, "wb"))
			file:write(text)
			file:close()
			print("  written: " .. path)
		end
	else
		print("  run with --apply to write them, then launcher.lua")
	end
end
os.exit(failed and 1 or 0)
