-- The taxi data of a game as the addon has it, with taxi node names and positions from the csv files.

---What the analysis modules share.
---@class AnalysisContext
---@field shim Shim
---@field util ScriptsUtil
---@field csv Csv
---@field dir string The folder of the scripts.
---@field dataDir string The folder with the csv files and the recorded flights.
---@field root string The folder of the addon.
---@field reload? fun() Forgets the loaded taxi data (after the sim file was changed).

---A taxi node from the csv files.
---@class TaxiDataNode
---@field name string
---@field x number
---@field y number
---@field z number
---@field map number

---A point of a path, as the addon has it in its db.
---@class TaxiDataPoint
---@field x number
---@field y number
---@field z number
---@field map number
---@field flags number
---@field delay number
---@field path number
---@field index number Position in the path, from 1.

---The taxi data of a game, and the simulation of the addon for it.
---@class TaxiData
---@field client TaxiTimerLib-1.0_GameFlavor
---@field lib TaxiTimerLib-1.0
---@field fineSpeeds table<number, boolean> Taxi maps flown at speeds between the multiples of 5.
---@field nodes table<number, TaxiDataNode> By taxi node id.
---@field paths table<number, table<number, number>> `paths[from][to]` is the id of the first path between two taxi nodes.
---@field points table<number, TaxiDataPoint> By point id.
---@field pathPoints table<number, number[]> The point ids of each path in flight order.
---@field pathEnds table<number, { from: number, to: number }> By path id, all paths (also the ones `paths` leaves out).
---@field pathNames? table<number, string>
---@field nodeName fun(id: number): string
---@field canLand fun(id: number): boolean False between two layers of a map, or where the map shows it for neither faction.
---@field pathName fun(path: number): string?

---Loads the taxi data of a game, once.
---@alias TaxiDataLoader fun(client: TaxiTimerLib-1.0_GameFlavor, simFile?: string): TaxiData?, string?

---@param ctx AnalysisContext
---@return TaxiDataLoader
return function(ctx)
	local shim = ctx.shim
	local util = ctx.util

	local cache = {} ---@type table<string, TaxiData>

	---The db of the addon has no names or positions.
	---@param client TaxiTimerLib-1.0_GameFlavor
	---@return table<number, TaxiDataNode>
	local function readNodes(client)
		local nodes = {} ---@type table<number, TaxiDataNode>
		local dir = ctx.dataDir .. "/csv_" .. client
		local file = ctx.csv.read(dir, "taxinodes")
		if not file then
			util.warn("no taxinodes.csv in %s/ so the taxi nodes have no names or positions", dir)
			return nodes
		end
		local columns, rows = file.columns, file.rows
		for _, row in ipairs(rows) do
			local id = tonumber(row[columns.ID or 0])
			if id then
				nodes[id] = {
					name = row[columns.Name_lang or 0] or ("node " .. id),
					x = tonumber(row[columns.Pos_0 or 0]) or 0,
					y = tonumber(row[columns.Pos_1 or 0]) or 0,
					z = tonumber(row[columns.Pos_2 or 0]) or 0,
					map = tonumber(row[columns.ContinentID or 0]) or 0,
				}
			end
		end
		return nodes
	end

	ctx.reload = function()
		cache = {}
	end

	return function(client, simFile)
		if cache[client] then
			return cache[client]
		end

		-- the library of the addon, so the simulation is the one of the addon
		local lib, err = shim.library(ctx.root, client, { sim = simFile })
		if not lib then
			return nil, string.format("unable to load the %s files of the addon: %s", client, tostring(err))
		end

		local NODES, HIDDEN = lib.DB.TAXINODES, lib.DB.TAXINODEFLAGS.HIDDEN
		local hidden = {} ---@type table<number, boolean>
		for _, chunk in ipairs(lib.DB.taxinodes or {}) do
			for _, row in ipairs(chunk) do
				hidden[row[NODES.ID]] = util.hasFlag(row[NODES.FLAGS], HIDDEN)
			end
		end

		local data ---@type TaxiData
		data = {
			client = client,
			lib = lib,
			nodes = readNodes(client),
			paths = {},
			pathEnds = {},
			fineSpeeds = {},
			points = {},
			pathPoints = {},
			canLand = function(id)
				return not lib.IsTransitNode(id) and not hidden[id]
			end,
			nodeName = function(id)
				local node = data.nodes[id]
				return node and node.name or ("node " .. tostring(id))
			end,
			pathName = function(path)
				if not data.pathNames then
					data.pathNames = {}
					for from, destinations in pairs(data.paths) do
						for to, id in pairs(destinations) do
							data.pathNames[id] = data.nodeName(from) .. " > " .. data.nodeName(to)
						end
					end
				end
				return data.pathNames[path]
			end,
		}

		-- path choice and points come from the library, so they are the ones of the addon
		local PATH = lib.DB.TAXIPATH
		for _, chunk in ipairs(lib.DB.taxipath or {}) do
			for _, row in ipairs(chunk) do
				local id, from, to = row[PATH.ID], row[PATH.FROMTAXINODE], row[PATH.TOTAXINODE]
				data.pathEnds[id] = { from = from, to = to }
				data.paths[from] = data.paths[from] or {}
				data.paths[from][to] = lib.GetTaxiPathId(from, to)
				local list = {} ---@type number[]
				for i, point in ipairs(lib.GetTaxiPathNodes(id) or {}) do
					list[i] = point.id
					data.points[point.id] = { x = point.x, y = point.y, z = point.z, map = point.map, flags = point.flags, delay = point.delay, path = id, index = i }
				end
				if #list > 0 then
					data.pathPoints[id] = list
				end
			end
		end

		cache[client] = data
		return data
	end
end
