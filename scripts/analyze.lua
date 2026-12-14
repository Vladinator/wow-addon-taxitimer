--[[

Compares the flights recorded by the addon against the taxi data, to show where the estimates are off and why, and what to change in the sim file of the game to make them better.

The estimates are made by the simulation of the addon itself (the library `libs/TaxiTimerLib` with the db and sim files of the game), so what is compared to is what the addon does.

To record flights turn recording on with `/taxitimer record` in the game, fly, then log out or reload so the saved variables are written.

After the summary of the flights it lists the lines to add, change or remove in the sim file of the game (`sim_mainline.lua`, `sim_forever.lua`, `sim_vanilla.lua` or `sim_classic.lua`) for its speeds to match what was flown.
The speeds of a taxi map come first (its speed, how it takes off and lands, and if it flies slower where the points are close to each other), then the taxi nodes whose mount flies at another speed (the whole flight is flown on the mount of the node it starts at), and a path only gets its own speeds if it is still off by a few seconds with those.
With `--apply` the changes are written to the sim file and the flights are analyzed again until nothing is left, so recording flights and running this is all it takes to keep the sim files up to date.
Before that it lists the flights the simulation is still off by with the sim file as it is now, and what makes each of them differ (the distance and how the taxi nodes were flown past, the speed of a path, loading).
Then how the game flies past taxi nodes where the simulation does it another way (`NODE_JOINS` and `RETRACE_EXCEPTIONS`), going by where the flights went, and where the bar shows such a taxi node (`NODE_STOPS`, which only moves it on the timeline) when a flight that landed there shows the route divides before it.
The gossip options that put the player on a flight we have nothing for (`gossipFlights` of the saved variables, kept in `data/recordings_gossip.lua`) are listed last, with the flights between the taxi nodes near where they started and ended that take as long as they did, and the line to add to `GossipToFlight` when it is clear which one it was.
Taxi nodes that every flight only passes through (never a start or an end, like Old Loamm Road between Zaralek Cavern and Ohn'ahran Plains) are found from the flights: the paths at them are judged from the flights that cross them, as they can not be flown on their own, and they are not suggested to be flown.
How a flight takes off and lands is told apart from the speeds of a path: what is flown slower than the taxi map where a flight begins or ends on a path is the speeds of taking off and landing of the path (`PATH_RAMPS`), and is only used there, as a flight that passes a taxi node keeps its speed.
Some paths change the flight speed as they pass their points. These speeds are not part of the client files, so recorded flights are the only source for them.

Runs in Lua 5.1 and later (use `lua`, `lua5.1`, `luajit` or the Lua of the Lua language server):

	lua scripts/analyze.lua [WTF/Account/.../SavedVariables/TaxiTimer.lua] [options]

Every flight is kept in `scripts/data/recordings.lua`: the flights of the saved variables that are not in it yet are added to it, and it is all of its flights that are analyzed, from old to new.
So the saved variables can be emptied (or be those of another account) without losing what the sim files were made from. Without the saved variables file the flights that were kept are analyzed.
The game can change how a route or a taxi map is flown. Every flight says which build of the game it was flown on, so where the flights of the newest build differ from those of an older build (a route takes 3 sec longer or shorter, or a taxi map is mostly flown at another speed) the older flights are left out, and the sim file follows the game as it is now. They stay in the file.
A flight is the same flight when it was picked at the same second, flew the same route in the same game and landed after the same time.

Options:

	--wow=FOLDER    take the flights from the saved variables of every game in the World of Warcraft folder (`_retail_`, `_classic_` and so on, in `WTF/Account/<account>/SavedVariables/TaxiTimer.lua`)
	--flight=N      show the details of flight N (as numbered in the summary), can be repeated
	--all           show the details of every flight
	--speeds        show the speed each path was flown at from each of its points, as lines for the PATH_SPEEDS table of the sim file
	--sim=FILE      the sim file to suggest changes to (default is the one of this addon for the game the flights were recorded on)
	--worst=SECONDS the seconds a flight must be off by with the sim file as it is now to be listed with what causes it (default 5)
	--coverage      show how much of each map has been flown, the paths that have no flight of their own yet (all on a small map, the shortest on a big one), and the maps without flights, to see where to fly next
	--checkpoints   for every taxi node a flight passed without landing, show when the simulation says it is reached against when the flight was at the same point, as the bar of the addon shows them
	--paths=TEXT    list the paths that leave the taxi nodes with TEXT in their name (can be repeated): the id of the path, its length in a straight line and how many flights flew it, to pick what to fly or to look up an id
	--early         list the flights that asked to land early (the stop button): when it was asked, where the flight landed and how long it went on for, to see where the point of no return is at a taxi node that is flown past
	--route=IDS     what the simulation says about a route (the ids of its taxi nodes in the order they are flown, like 2,6,8): how long it takes, where each taxi node is on the bar and when the flight lands at it after a stop, without needing a flight of it
	--compare=N,M   how far apart flights N and M were at the same seconds after take off, and when they left each other, to see where two flights that begin the same way go different ways
	--joins         list every taxi node that was flown past with the points that were flown there, to see where the simulation flies past a node another way than the game
	--prune[=MAP]   look at the entries of the sim file for single paths (PATH_SPEEDS and PATH_RAMPS) and suggest taking out the ones the flights do not need, for one taxi map or all of them (in place of the other suggestions, run the analysis again after)
	--check         check the simulation against the baseline (`data/baseline.lua`, the seconds it was off by for every flight when it was accepted as good) in place of the analysis: it fails (exit code 1) if the paths of a flight are more than the tolerance further off in all (the whole flight where its paths were not seen), and says which, so a change that makes timers worse is found before it is accepted
	--update-baseline make what the simulation does now the baseline (after a change that was looked into and is good)
	--tolerance=S   the seconds a flight can get worse by for --check (default 1)
	--baseline=FILE the file the baseline is kept in (default is `data/baseline.lua` next to this script)
	--audit         make the entries of the sim files for single taxi nodes and paths again from the flights alone (in a copy, the sim files are not changed) and list the ones that differ, in place of the analysis. Each group of entries that differs is then taken out and made again on its own, with the rest of the sim file in place, which is what tells if it holds up (this takes half an hour). It lists what was written by hand, what the analysis no longer makes, and what the flights do not need, each with what its flights are off by with and without it
	--todo-all      also list what is left that is about less than 3 sec, which is not listed otherwise
	--mapchanges    list where the flights went from one map to another: if they were held up (a loading screen) or set down elsewhere there, and if the library flies or jumps it
	--only=NAME     only look at the flights recorded on this game (mainline, forever, classic or vanilla): the baseline keeps what it has for the others and nothing is written to their sim files, not with --audit
	--apply         write the suggested changes to the sim file, and analyze again until there is nothing left to change (the suggestions that need more flights are shown and left out)
	--routine       all of what is done after flying, in one run: --apply, then the check against the baseline (which is updated when nothing is worse), the audit, a summary of the new flights, and the list of flights that would settle what is left with what the audit found
	After the suggestions it lists the flights that would settle what is left, each a route that is not recorded yet (a recorded route flown again shows nothing new). With --apply the list is kept in `data/todo.lua`, and the next time it says what the new flights settled.
	--archive=FILE  the file every flight is kept in (default is `data/recordings.lua` next to this script)
	--no-archive    only look at the flights of the saved variables, and do not keep them
	--keep-old      also use the flights from before the game changed how their route or taxi map is flown
	--no-suggest    do not show the suggested changes to the sim file
	--client=NAME   use the data of this game (mainline, forever, classic or vanilla) instead of what the flight was recorded on
	--near=YARDS    how close we have to pass a point for it to count as flown (default 25)
	--far=YARDS     how far from a point we have to stay for it to count as not flown (default 60)

--]]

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

local NEW_OFF_SECONDS = 2 -- seconds a new flight is off by after the changes before the summary of `--routine` names it
local printGossip = dofile(scriptDir .. "/src/analysis/gossip.lua")(ctx)
local gossipDb = dofile(scriptDir .. "/src/analysis/gossipdb.lua")(ctx)

local printf, warn = ctx.util.printf, ctx.util.warn

local opts = parseOptions(arg or {}, scriptPath)
local records, source, gossipRecords = loadRecords(opts)

-- the game to compare a flight to, newer records say which game they are from, named like its db file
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

-- the analyses of the flights with the files of the addon as they are now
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
				-- a flight that landed early at a taxi node is also the flight of the route up to it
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

-- the lines to change in the sim file, written and analyzed again with `--apply` as a change can make room for another (the speed of a taxi map changes what its paths need)
---@param analyses FlightAnalysis[]
---@return FlightAnalysis[] analyses The analyses after the changes.
---@return SuggestedChanges[] suggested What is still suggested after them.
---@return number written How many changes were written.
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
			-- what is the same in the other games is written to them too
			-- (not with --only: the flights of the other game are not looked at then, and they say what is its own)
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

-- what is left: the flights that would tell, and what no flight can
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

-- The baseline as it is in the last commit, in a file of its own, where it is not the one that is there now.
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

-- the details of the flights that were asked for
---@param analyses FlightAnalysis[]
---@return number shown How many flights.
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
-- only with the files of the addon, another sim file is a trial
if opts.apply and not opts.simFile and #resolved > 0 then
	-- an option that two flights say different things about is not written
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
	-- what is done by hand after flying, in the order it is done
	print("\nAgainst the baseline")
	local ok, fresh = checkBaseline(analyses, opts)
	-- each check allows a flight a little, which adds up over the checks since the last commit: against the baseline of that commit it does not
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
