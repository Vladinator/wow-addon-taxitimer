-- The command line of `analyze.lua`.

---What was asked for on the command line.
---@class AnalysisOptions
---@field file? string The saved variables file.
---@field wowDir? string The World of Warcraft folder, to look for the saved variables of every game in.
---@field wanted table<number, boolean> The flights to show the details of.
---@field all boolean
---@field speeds boolean
---@field suggest boolean
---@field joins boolean
---@field client? TaxiTimerLib-1.0_GameFlavor The game to use instead of the one the flights were recorded on.
---@field only? TaxiTimerLib-1.0_GameFlavor Only the flights recorded on this game are looked at.
---@field routine boolean All of what is done after flying, one after the other: write the changes, check and keep the baseline, audit, and say what is left.
---@field audit boolean Make the entries of the sim files again from the flights and list what differs, in place of the analysis.
---@field simFile? string
---@field coverage boolean
---@field mapChanges boolean List where the flights went from one map to another.
---@field todoAll boolean List what is left that is about less than a few seconds too.
---@field route number[] The taxi nodes of a route to show the simulation of.
---@field compare number[] The numbers of the two flights to compare.
---@field paths string[] Text of the names of the taxi nodes to list the paths of.
---@field early boolean List the flights that asked to land early.
---@field checkpoints boolean Show when the taxi nodes along the way are reached.
---@field keepSuperseded boolean
---@field archivePath? string The file every flight is kept in.
---@field apply boolean
---@field check boolean Check the simulation against the baseline, in place of the analysis.
---@field updateBaseline boolean Make what the simulation does now the baseline.
---@field tolerance number The seconds a flight can get worse by compared to the baseline.
---@field baselinePath string The file the baseline is kept in.
---@field prune boolean Look at the entries of the sim file for single paths that are not needed, in place of the other suggestions.
---@field pruneMap? number Only look at the taxi map.
---@field worstSeconds number
---@field near number
---@field far number

local GAMES = { mainline = true, forever = true, classic = true, vanilla = true } -- what `--only` can be

---@param ctx AnalysisContext
---@return fun(args: string[], scriptPath: string): AnalysisOptions
return function(ctx)
	local shim = ctx.shim
	local warn = ctx.util.warn

	---@param scriptPath string
	---@return never
	local function usage(scriptPath)
		warn("usage: lua %s [SavedVariables/TaxiTimer.lua] [--wow=FOLDER] [--flight=N] [--all] [--speeds] [--joins] [--coverage] [--mapchanges] [--todo-all] [--checkpoints] [--early] [--paths=TEXT] [--route=ID,ID,...] [--compare=N,M] [--apply] [--routine] [--audit] [--only=GAME] [--check] [--update-baseline] [--tolerance=1] [--baseline=FILE] [--prune[=MAP]] [--archive=FILE] [--no-archive] [--keep-old] [--worst=5] [--sim=FILE] [--no-suggest] [--client=mainline|forever|classic|vanilla] [--near=25] [--far=60]", scriptPath)
		os.exit(1)
	end

	return function(args, scriptPath)
		---@type AnalysisOptions
		local opts = {
			wanted = {},
			all = false,
			speeds = false,
			suggest = true,
			joins = false,
			coverage = false,
			mapChanges = false,
			todoAll = false,
			checkpoints = false,
			early = false,
			paths = {},
			route = {},
			compare = {},
			keepSuperseded = false,
			archivePath = ctx.dataDir .. "/recordings.lua",
			apply = false,
			check = false,
			audit = false,
			routine = false,
			updateBaseline = false,
			tolerance = 1,
			baselinePath = ctx.dataDir .. "/baseline.lua",
			prune = false,
			worstSeconds = 5,
			near = 25,
			far = 60,
		}

		for _, option in ipairs(args) do
			if option:match("^--flight=%d+$") then
				opts.wanted[tonumber(option:match("=(%d+)")) or 0] = true
			elseif option == "--all" then
				opts.all = true
			elseif option == "--speeds" then
				opts.speeds = true
			elseif option == "--keep-old" then
				opts.keepSuperseded = true
			elseif option == "--no-archive" then
				opts.archivePath = nil
			elseif option:match("^--archive=.+$") then
				opts.archivePath = option:match("=(.+)$")
			elseif option == "--apply" then
				opts.apply = true
			elseif option == "--check" then
				opts.check = true
			elseif option == "--update-baseline" then
				opts.updateBaseline = true
			elseif option:match("^--tolerance=[%d.]+$") then
				opts.tolerance = tonumber(option:match("=([%d.]+)")) or opts.tolerance
			elseif option:match("^--baseline=.+$") then
				opts.baselinePath = option:match("=(.+)$")
			elseif option == "--prune" then
				opts.prune = true
			elseif option:match("^--prune=%d+$") then
				opts.prune = true
				opts.pruneMap = tonumber(option:match("=(%d+)"))
			elseif option == "--coverage" then
				opts.coverage = true
			elseif option == "--todo-all" then
				opts.todoAll = true
			elseif option == "--mapchanges" then
				opts.mapChanges = true
			elseif option:match("^--paths=.+$") then
				opts.paths[#opts.paths + 1] = option:match("^--paths=(.+)$")
			elseif option:match("^--route=[%d,]+$") then
				opts.route = {}
				for id in option:gmatch("%d+") do
					opts.route[#opts.route + 1] = tonumber(id) or 0
				end
			elseif option:match("^--compare=%d+,%d+$") then
				opts.compare = { tonumber(option:match("=(%d+),")) or 0, tonumber(option:match(",(%d+)$")) or 0 }
			elseif option == "--early" then
				opts.early = true
			elseif option == "--checkpoints" then
				opts.checkpoints = true
			elseif option:match("^--worst=[%d.]+$") then
				opts.worstSeconds = tonumber(option:match("=([%d.]+)")) or opts.worstSeconds
			elseif option == "--joins" then
				opts.joins = true
			elseif option == "--no-suggest" then
				opts.suggest = false
			elseif option:match("^--wow=.+$") then
				opts.wowDir = option:match("^--wow=(.+)$")
			elseif option:match("^--sim=.+$") then
				opts.simFile = option:match("^--sim=(.+)$")
			elseif option == "--routine" then
				opts.routine = true
				opts.apply = true
			elseif option == "--audit" then
				opts.audit = true
			elseif option:match("^--only=%w+$") then
				opts.only = option:match("=(%w+)") --[[@as TaxiTimerLib-1.0_GameFlavor]]
			elseif option:match("^--client=%w+$") then
				opts.client = option:match("=(%w+)") --[[@as TaxiTimerLib-1.0_GameFlavor]]
			elseif option:match("^--near=[%d.]+$") then
				opts.near = tonumber(option:match("=([%d.]+)")) or opts.near
			elseif option:match("^--far=[%d.]+$") then
				opts.far = tonumber(option:match("=([%d.]+)")) or opts.far
			elseif not opts.file and option:sub(1, 2) ~= "--" then
				opts.file = option
			else
				warn("unknown option %s", option)
				os.exit(1)
			end
		end

		if opts.only and not GAMES[opts.only] then
			warn("--only=%s is not a game, the games are mainline, forever, classic and vanilla", opts.only)
			os.exit(1)
		end
		if opts.file and not shim.readfile(opts.file) then
			usage(scriptPath)
		end
		if not opts.file and not opts.wowDir and not (opts.archivePath and shim.readfile(opts.archivePath)) then
			usage(scriptPath) -- without saved variables the flights that were kept are analyzed, if there are any
		end

		return opts
	end
end
