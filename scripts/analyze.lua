-- Compares recorded flights to the simulation and suggests or writes sim file changes; see `scripts/README.md`.

local scriptPath = arg and arg[0] or "scripts/analyze.lua"
local scriptDir = scriptPath:match("^(.*)[/\\][^/\\]*$") or "."
local shim = dofile(scriptDir .. "/src/shared/shim.lua") ---@type Shim

---@type AnalysisContext
local ctx = {
	shim = shim,
	dir = scriptDir,
	dataDir = scriptDir .. "/data",
	root = scriptDir:match("^(.*)[/\\][^/\\]*$") or (scriptDir == "." and ".." or "."),
	util = dofile(scriptDir .. "/src/shared/util.lua"),
	csv = dofile(scriptDir .. "/src/shared/csv.lua"),
}
local loadData = dofile(scriptDir .. "/src/analysis/data.lua")(ctx) ---@type TaxiDataLoader
local Flight = dofile(scriptDir .. "/src/analysis/flight.lua")(ctx)
local suggestAll = dofile(scriptDir .. "/src/analysis/suggest.lua")(ctx)
local applyChanges = dofile(scriptDir .. "/src/analysis/apply.lua")(ctx) ---@type ApplyChanges
local mirrorChanges, mirrorAll = dofile(scriptDir .. "/src/analysis/mirror.lua")(ctx, loadData, applyChanges)
local parseOptions = dofile(scriptDir .. "/src/analysis/options.lua")(ctx)
local loadRecords = dofile(scriptDir .. "/src/analysis/records.lua")(ctx)
local leaveOutSuperseded = dofile(scriptDir .. "/src/analysis/superseded.lua")(ctx)
local guards = dofile(scriptDir .. "/src/analysis/guards.lua")(ctx)
local printSummary = dofile(scriptDir .. "/src/analysis/summary.lua")(ctx)
local printSpeeds = dofile(scriptDir .. "/src/analysis/speeds.lua")(ctx)
local printCoverage = dofile(scriptDir .. "/src/analysis/coverage.lua")(ctx)
local mapChanges = dofile(scriptDir .. "/src/analysis/mapchanges.lua")()
local printCheckpoints = dofile(scriptDir .. "/src/analysis/checkpoints.lua")(ctx)
local printPaths = dofile(scriptDir .. "/src/analysis/paths.lua")()
local printEarly = dofile(scriptDir .. "/src/analysis/early.lua")()
local printRoute = dofile(scriptDir .. "/src/analysis/route.lua")(loadData)
local printCompare = dofile(scriptDir .. "/src/analysis/compare.lua")()
local checkBaseline = dofile(scriptDir .. "/src/analysis/check.lua")(ctx)
local audit = dofile(scriptDir .. "/src/analysis/audit.lua")(ctx)
local todo = dofile(scriptDir .. "/src/analysis/todo.lua")(ctx)
local outdated = dofile(scriptDir .. "/src/analysis/outdated.lua")(ctx)

local NEW_OFF_SECONDS = 2 -- seconds off before the `--routine` summary names a new flight
local printGossip = dofile(scriptDir .. "/src/analysis/gossip.lua")(ctx)
local gossipDb = dofile(scriptDir .. "/src/analysis/gossipdb.lua")(ctx)

local printf, warn = ctx.util.printf, ctx.util.warn

local opts = parseOptions(arg or {}, scriptPath)
local records, source, gossipRecords = loadRecords(opts)

-- newer records name their game, like its db file
---@param record { flavor?: TaxiTimerLib-1.0_GameFlavor, project?: number }
---@return TaxiTimerLib-1.0_GameFlavor
local function getClient(record)
	if type(record.flavor) == "string" then
		return record.flavor
	end
	local project = record.project or 1
	if project == 1 then return "mainline" end
	if project == 2 then return "vanilla" end
	return "classic"
end

---@param quiet? boolean
---@return FlightAnalysis[]
local function analyzeFlights(quiet)
	local list = {} ---@type FlightAnalysis[]
	for index, record in ipairs(records) do
		if type(record) ~= "table" or record.version ~= 1 then
			if not quiet then
				warn("flight %s skipped as it is not in a format this script knows", tostring(index))
			end
		elseif not opts.only or opts.audit or getClient(record) == opts.only then
			local data, dataErr = loadData(opts.client or getClient(record), opts.simFile)
			if not data then
				if not quiet then
					warn("flight %s skipped: %s", tostring(index), tostring(dataErr))
				end
			else
				local flight = Flight.new(index, record, data, opts.near, opts.far)
				list[#list + 1] = flight
				-- a flight that landed early is also the flight of the route up to there
				local prefix, node = flight:landedEarlyRecord()
				if prefix and node then
					local pseudo = Flight.new(index, prefix, data, opts.near, opts.far)
					pseudo.warnings[#pseudo.warnings + 1] = string.format("this is flight %d as if its route ended at the taxi node %d of it, where it landed after asking to land early (what it did before that is all that is used)", index, node)
					list[#list + 1] = pseudo
				end
			end
		end
	end
	Flight.findFineSpeeds(list)
	return list
end

-- repeated with `--apply`: a change can make room for another
---@param analyses FlightAnalysis[]
---@return FlightAnalysis[] analyses
---@return SuggestedChanges[] suggested
---@return number written
local function suggestChanges(analyses)
	local suggested = suggestAll(analyses, opts.simFile, opts.joins, opts.prune, opts.pruneMap)
	local total = 0
	for pass = 1, opts.apply and 5 or 0 do
		local written = 0
		for _, changes in ipairs(suggested) do
			local count, held, lines = applyChanges(changes.simFile, changes.lines, changes.data)
			written = written + count
			printf("\n%d change%s written to %s\n", count, count == 1 and "" or "s", changes.simFile)
			for _, line in ipairs(held) do
				print("  not written, it needs more flights or a look: " .. line)
			end
			-- mirrored to the other games; not with --only, their flights are not looked at
			if not opts.simFile and not opts.only then
				written = written + mirrorChanges(changes.data.client, changes.simFile, lines, analyses)
				if pass == 1 then
					written = written + mirrorAll(changes.data.client, changes.simFile, analyses)
				end
			end
		end
		total = total + written
		if written == 0 then
			break
		end
		if ctx.reload then
			ctx.reload()
		end
		analyses = analyzeFlights(true)
		guards.apply(analyses)
		if not opts.keepSuperseded then
			leaveOutSuperseded(analyses)
		end
		printf("\nAgain with the changes (pass %d)\n", pass + 1)
		suggested = suggestAll(analyses, opts.simFile, false, opts.prune, opts.pruneMap)
	end
	if opts.apply then
		local off, count = 0, 0
		for _, a in ipairs(analyses) do
			local errorNow = not a.incomplete and a:errorNow() or nil
			if errorNow then
				count = count + 1
				off = off + (math.abs(errorNow) >= opts.worstSeconds and 1 or 0)
			end
		end
		printf("\nwith the sim file as it is now %d of %d flights are off by %s sec or more\n", off, count, tostring(opts.worstSeconds))
	end
	return analyses, suggested, total
end

---@param analyses FlightAnalysis[]
---@param suggested SuggestedChanges[]
local function printTodo(analyses, suggested)
	for _, changes in ipairs(suggested) do
		local flights = {} ---@type FlightAnalysis[]
		for _, a in ipairs(analyses) do
			if a.data.client == changes.data.client then
				flights[#flights + 1] = a
			end
		end
		local items = todo.list(flights, changes.lines, changes.notes)
		for _, item in ipairs(outdated(flights)) do
			items[#items + 1] = item
		end
		todo.print(items, changes.data, opts.todoAll)
		if opts.apply and not opts.simFile then
			todo.since(changes.data.client, items, flights)
		end
	end
end

-- The baseline of the last commit as a temp file, nil if it is unchanged.
---@return string? path
local function committedBaseline()
	local pipe = io.popen(string.format('git -C "%s" show HEAD:scripts/data/baseline.lua 2>%s', ctx.root, package.config:sub(1, 1) == "\\" and "NUL" or "/dev/null"))
	local text = pipe and pipe:read("*a") or ""
	if pipe then
		pipe:close()
	end
	local now = shim.readfile(opts.baselinePath)
	if text == "" or not now or text:gsub("\r\n", "\n") == now:gsub("\r\n", "\n") then
		return nil
	end
	local path = os.tmpname()
	local file = io.open(path, "wb")
	if not file then
		return nil
	end
	file:write(text)
	file:close()
	return path
end

---@param analyses FlightAnalysis[]
---@return number shown
local function printDetails(analyses)
	local shown = 0
	for _, a in ipairs(analyses) do
		if opts.all or opts.wanted[a.index] then
			print("\n" .. string.rep("-", 100) .. "\n" .. a:report())
			shown = shown + 1
		end
	end
	return shown
end

local analyses = analyzeFlights()
local guarded = guards.apply(analyses)
local superseded = opts.keepSuperseded and {} or leaveOutSuperseded(analyses)
if opts.check or opts.updateBaseline then
	os.exit(checkBaseline(analyses, opts) and 0 or 1)
end
if opts.audit then
	audit(analyses, opts, scriptPath)
	os.exit(0)
end
printSummary(analyses, superseded, guarded, source, opts.worstSeconds)

local suggested, written = {}, 0 ---@type SuggestedChanges[], number
if opts.suggest and #analyses > 0 then
	analyses, suggested, written = suggestChanges(analyses)
end

local shown = printDetails(analyses)
if opts.speeds then
	printSpeeds(analyses)
	shown = shown + 1
end
if opts.coverage then
	printCoverage(analyses)
	shown = shown + 1
end
if opts.mapChanges then
	print(table.concat(mapChanges(analyses), "\n"))
	shown = shown + 1
end
if opts.checkpoints then
	printCheckpoints(analyses)
	shown = shown + 1
end
if opts.early then
	printEarly(analyses)
	shown = shown + 1
end
if #opts.route > 0 then
	printRoute(analyses, opts.route, opts.client)
	shown = shown + 1
end
if #opts.compare == 2 then
	printCompare(analyses, opts.compare[1], opts.compare[2])
	shown = shown + 1
end
if #opts.paths > 0 then
	printPaths(analyses, opts.paths)
	shown = shown + 1
end

local resolved = printGossip(gossipRecords, loadData, getClient, analyses, gossipDb.read())
-- another sim file is a trial
if opts.apply and not opts.simFile and #resolved > 0 then
	-- not written where two flights disagree on an option
	local byOption, conflicts = {}, {} ---@type table<string, GossipDbEntry>, table<string, boolean>
	for _, entry in ipairs(resolved) do
		local key = entry.flavor .. " " .. entry.id
		local other = byOption[key]
		if other and (other.from ~= entry.from or other.to ~= entry.to) then
			conflicts[key] = true
		end
		byOption[key] = byOption[key] or entry
	end
	local entries = {} ---@type GossipDbEntry[]
	for _, entry in ipairs(resolved) do
		if not conflicts[entry.flavor .. " " .. entry.id] then
			entries[#entries + 1] = entry
		end
	end
	for key in pairs(conflicts) do
		print("  not written: the flights of the gossip option " .. key .. " do not agree on where it goes")
	end
	printf("\n%d gossip option%s written to %s\n", gossipDb.write(entries), #entries == 1 and "" or "s", gossipDb.file)
end

if opts.routine then
	print("\nAgainst the baseline")
	local ok, fresh = checkBaseline(analyses, opts)
	-- the slack of each check adds up since the last commit, so its baseline is checked too
	local committed = ok and committedBaseline()
	if committed then
		print("\nAgainst the baseline of the last commit")
		local kept = opts.baselinePath
		opts.baselinePath = committed
		ok = checkBaseline(analyses, opts)
		opts.baselinePath = kept
		os.remove(committed)
	end
	if ok then
		opts.updateBaseline = true
		checkBaseline(analyses, opts)
	end
	audit(analyses, opts, scriptPath, true)
	print("\n  all of it is made again at once there, which can come out another way than one fit on its own does: --audit alone tells which of it holds up (it takes half an hour)")

	print("\nSummary")
	printf("  %d flight%s not in the baseline before, %d change%s written\n", #fresh, #fresh == 1 and "" or "s", written, written == 1 and "" or "s")
	for _, flight in ipairs(fresh) do
		if math.abs(flight.error) >= NEW_OFF_SECONDS then
			printf("    flight %d is off by %+.1f sec: %s\n", flight.analysis.index, flight.error, flight.analysis:routeName())
		end
	end
	print(ok and "  no flight is further off than it was, and the baseline is what the simulation does now" or "  THE BASELINE IS NOT UPDATED: something is further off than it was, see the lines with worse above")
	printTodo(analyses, suggested)
elseif not opts.prune then
	printTodo(analyses, suggested)
end

if shown == 0 then
	print("\nuse --flight=N or --all to see the details of flights, --speeds for the speed of each path, --joins for how the taxi nodes were flown past, --coverage for where to fly next")
end
