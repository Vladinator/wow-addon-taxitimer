-- Reads the taxi data of a game from its csv files and writes its db file and svg maps, for `launcher.lua`.

local scriptDir = (arg and arg[0] or "scripts/launcher.lua"):match("^(.*)[/\\][^/\\]*$") or "." -- arg[0] is `launcher.lua`
local csv = dofile(scriptDir .. "/src/shared/csv.lua") ---@type Csv
local util = dofile(scriptDir .. "/src/shared/util.lua") ---@type ScriptsUtil

---@class TaxiParserNode
---@field label string
---@field x number
---@field y number
---@field z number
---@field id number
---@field map number
---@field flags number
---@field color string

---@class TaxiParserPath
---@field id number
---@field from number
---@field to number
---@field color string

---@class TaxiParserPoint
---@field id number
---@field pathid number
---@field x number
---@field y number
---@field z number
---@field map number
---@field color string

---The taxi nodes a taxi node has a path to.
---@class TaxiParserDirect
---@field destinations table<number, TaxiParserNode> By taxi node id.
---@field order number[] In the order found.

---What is drawn in the svg files.
---@class TaxiParserDrawing
---@field taxipath TaxiParserPath[]
---@field taxinodes TaxiParserNode[]
---@field taxipathnode table<number, TaxiParserPoint[]> By path.
---@field taxipathnodeOrder number[] Paths in drawing order.
---@field direct table<number, TaxiParserDirect> By taxi node id.
---@field directOrder number[]

---@class TaxiParser
---@field client string
---@field dir string
---@field db table<string, CsvTable> By file name.
---@field pdb? TaxiParserDrawing
---@field unknownMaps? table<number, boolean>

---@class TaxiParserModule
local taxiparser = {}

-- in the order they are written to the db file
local FILES = { "taxinodes", "taxipath", "taxipathnode" }

-- the columns written to the db file: the addon relies on them and on their csv order
local FIELDS = {
	taxinodes = { ID = true, Flags = true }, -- the library's own flags, see `NODE_FLAGS`
	taxipath = { ID = true, FromTaxiNode = true, ToTaxiNode = true },
	taxipathnode = { Loc_0 = true, Loc_1 = true, Loc_2 = true, ID = true, PathID = true, ContinentID = true, Flags = true, Delay = true },
}

local LIB_NAME = "TaxiTimerLib-1.0" -- its types are what the db file is made of

local TYPES = { TAXINODES = "TaxiNodesStruct", TAXIPATH = "TaxiPathStruct", TAXIPATHNODE = "TaxiPathNodeStruct" }

local ROWS_PER_CHUNK = 8192 -- a function can only have so many constants

local format, concat = string.format, table.concat

local toInt = csv.toInt

-- What the library needs to know of a taxi node, as bits of its db flags (written as `TAXINODEFLAGS` too).
-- The first two are the faction: both is neutral, neither undefined.
local NODE_FLAGS = {
	{ "ALLIANCE", 0x1 },
	{ "HORDE", 0x2 },
	{ "HIDDEN", 0x4 }, -- shown for neither faction: only passed, or no longer in the game
	{ "TRANSIT", 0x10 }, -- where a flight changes map layer: passed, never landed at
	{ "PASS", 0x8 }, -- can be passed without landing: not if only a start or end, or only for players that pass its condition
}

-- `TaxiNodes.Flags` of the csv files
local TAXI_NODE_ALLIANCE, TAXI_NODE_HORDE, TAXI_NODE_CONDITION, TAXI_NODE_END_POINT_ONLY, TAXI_NODE_MAP_LAYER_TRANSITION = 0x1, 0x2, 0x8, 0x20, 0x200

---Makes the csv flags of a taxi node into `NODE_FLAGS`; a game can have its own.
---@alias TaxiParserNodeRule fun(flags: number, mountHorde: number, mountAlliance: number): table<string, boolean>
---@type table<string, TaxiParserNodeRule>
local NODE_RULES = {}

-- A shown taxi node is for the faction shown; a hidden one for the faction with a mount for it (Horde first).
-- Not passed if it is only for a condition, or only a start or an end.
function NODE_RULES.default(flags, mountHorde, mountAlliance)
	local alliance, horde = util.hasFlag(flags, TAXI_NODE_ALLIANCE), util.hasFlag(flags, TAXI_NODE_HORDE)
	local hidden = not alliance and not horde
	if hidden then
		alliance, horde = mountAlliance ~= 0, mountHorde ~= 0
	end
	return {
		ALLIANCE = alliance,
		HORDE = horde,
		HIDDEN = hidden,
		PASS = not util.hasFlag(flags, TAXI_NODE_CONDITION) and not util.hasFlag(flags, TAXI_NODE_END_POINT_ONLY),
		TRANSIT = util.hasFlag(flags, TAXI_NODE_MAP_LAYER_TRANSITION),
	}
end

local NETWORK_MIN_NODES = 3 -- shown taxi nodes a network needs

-- Taxi nodes no path links to the larger rest of their continent are a network (`taxinetworks`) with its own speeds, like the Great Eagles or the Kul Tiras ferries.
-- The two factions are not networks beside each other: the larger one must be for a faction of the network.
---@param nodes CsvTable
---@param paths CsvTable
---@param shown table<number, { alliance: boolean, horde: boolean }> Taxi nodes the map shows, and for whom.
---@return { id: number, nodes: number[], name: string }[] networks Id is the lowest shown node, name is that node's and its map's (`ContinentID`).
local function findNetworks(nodes, paths, shown)
	local continent, linked, name = {}, {}, {} ---@type table<number, number>, table<number, number[]>, table<number, string>
	local ids = {} ---@type number[]
	for i, row in ipairs(nodes.rows) do
		ids[i] = toInt(row[nodes.columns.ID])
		continent[ids[i]] = toInt(row[nodes.columns.ContinentID])
		linked[ids[i]] = {}
		name[ids[i]] = row[nodes.columns.Name_lang] or "?"
	end
	for _, row in ipairs(paths.rows) do
		local from, to = toInt(row[paths.columns.FromTaxiNode]), toInt(row[paths.columns.ToTaxiNode])
		if linked[from] and linked[to] then
			table.insert(linked[from], to)
			table.insert(linked[to], from)
		end
	end
	table.sort(ids)
	-- linked taxi nodes, with the shown ones of each on the continent most of them are on
	---@type { nodes: number[], lowest: number, count: number, continent: number, alliance: boolean, horde: boolean }[]
	local groups = {}
	local seen = {} ---@type table<number, boolean>
	for _, id in ipairs(ids) do
		if not seen[id] then
			seen[id] = true
			local group = { nodes = { id }, lowest = 0, count = 0, continent = 0, alliance = false, horde = false }
			local onContinent, most = {}, 0 ---@type table<number, number>, number
			local at = 1
			while group.nodes[at] do
				local node = group.nodes[at]
				at = at + 1
				if shown[node] then
					group.count = group.count + 1
					group.alliance, group.horde = group.alliance or shown[node].alliance, group.horde or shown[node].horde
					group.lowest = group.lowest == 0 and node or math.min(group.lowest, node)
					onContinent[continent[node]] = (onContinent[continent[node]] or 0) + 1
					if onContinent[continent[node]] > most then
						most, group.continent = onContinent[continent[node]], continent[node]
					end
				end
				for _, other in ipairs(linked[node]) do
					if not seen[other] then
						seen[other] = true
						group.nodes[#group.nodes + 1] = other
					end
				end
			end
			groups[#groups + 1] = group
		end
	end
	local networks = {} ---@type { id: number, nodes: number[], name: string }[]
	for _, group in ipairs(groups) do
		local beside = false
		for _, other in ipairs(groups) do
			beside = beside or (other.continent == group.continent and other.count > group.count and ((other.alliance and group.alliance) or (other.horde and group.horde)))
		end
		if beside and group.count >= NETWORK_MIN_NODES then
			table.sort(group.nodes)
			networks[#networks + 1] = { id = group.lowest, nodes = group.nodes, name = format("%s (map %d)", name[group.lowest], group.continent) }
		end
	end
	table.sort(networks, function(a, b) return a.id < b.id end)
	return networks
end

---The taxi nodes as written to the db file: id and `NODE_FLAGS`.
---@param nodes CsvTable
---@param client string
---@return CsvTable
---@return table<number, { alliance: boolean, horde: boolean }> shown Taxi nodes the map shows, and for whom.
local function deriveNodes(nodes, client)
	local rule = NODE_RULES[client] or NODE_RULES.default
	local c = nodes.columns
	local rows = {} ---@type string[][]
	local shown = {} ---@type table<number, { alliance: boolean, horde: boolean }>
	for _, row in ipairs(nodes.rows) do
		local node = rule(toInt(row[c.Flags]), toInt(row[c.MountCreatureID_0]), toInt(row[c.MountCreatureID_1]))
		local derived = 0
		for _, flag in ipairs(NODE_FLAGS) do
			if node[flag[1]] then
				derived = derived + flag[2]
			end
		end
		if not node.HIDDEN then
			shown[toInt(row[c.ID])] = { alliance = node.ALLIANCE, horde = node.HORDE }
		end
		rows[#rows + 1] = { tostring(toInt(row[c.ID])), tostring(derived) }
	end
	return { headers = { "ID", "Flags" }, rows = rows, columns = { ID = 1, Flags = 2 } }, shown
end

---As written in lua: numbers as they are, the rest in quotes.
---@param value string
---@return string?
local function luaValue(value)
	if value == "" then
		return nil
	end
	local number = value:gsub(",", ".")
	if tonumber(number) and number:match("^%-?[%d%.]+[eE]?[%-+]?%d*$") then
		return number
	end
	return '"' .. value:gsub('"', '\\"') .. '"'
end

--
-- MARK: The parser
--

---@class TaxiParser
local Parser = {}
Parser.__index = Parser

---@param client string Named like its db file.
---@param dir string The csv folder.
---@return TaxiParser
function taxiparser.new(client, dir)
	return setmetatable({ client = client, dir = dir, db = {} }, Parser)
end

---@param dir string
---@return boolean
function taxiparser.exists(dir)
	return csv.exists(dir, "taxipath")
end

---The points of the paths are sorted by node index: the dumps are not in flight order, and the addon relies on it.
function Parser:read()
	local db = {} ---@type table<string, CsvTable>
	for _, name in ipairs(FILES) do
		local file = csv.read(self.dir, name)
		if file then
			local columns, rows = file.columns, file.rows
			if name == "taxipathnode" then
				if columns.PathID and columns.NodeIndex and columns.ID then
					local keyed = {} ---@type { [1]: string[], [2]: number, [3]: number, [4]: number }[]
					for i, row in ipairs(rows) do
						keyed[i] = { row, toInt(row[columns.PathID]), toInt(row[columns.NodeIndex]), toInt(row[columns.ID]) }
					end
					table.sort(keyed, function(a, b)
						if a[2] ~= b[2] then return a[2] < b[2] end
						if a[3] ~= b[3] then return a[3] < b[3] end
						return a[4] < b[4]
					end)
					for i, entry in ipairs(keyed) do
						rows[i] = entry[1]
					end
				else
					io.stderr:write(format("[%s] unable to sort the path nodes as the PathID, NodeIndex or ID column is missing\n", self.client))
				end
			end
			db[name] = file
		end
	end
	self.db = db
	self.pdb = nil
end

---@return boolean
function Parser:canProcess()
	return self.db.taxinodes ~= nil and self.db.taxipath ~= nil and self.db.taxipathnode ~= nil
end

--
-- MARK: The db file
--

---The type name of the rows of a file in the db file.
---@param name string The file name in upper case.
---@param items boolean For the list of rows, not the table of columns.
---@return string
local function annotation(name, items)
	local type = TYPES[name]
	if not type then
		return ""
	end
	if items then
		return "---@type " .. LIB_NAME .. "_" .. (type:gsub("Struct$", "RowChunks")) .. "\r\n"
	end
	return "---@class " .. LIB_NAME .. "_" .. type .. "\r\n"
end

---The lines that give each written column its index.
---@param headers string[]
---@param selected table<string, boolean>
---@return string
local function fieldList(headers, selected)
	local fields, index = {}, 0
	for _, header in ipairs(headers) do
		if selected[header] then
			index = index + 1
			local field = header:upper():gsub("%[", "_"):gsub("%]", "")
			fields[#fields + 1] = field .. " = " .. index
		end
	end
	return concat(fields, ",\r\n\t")
end

---The rows with the written columns only.
---@param data CsvTable
---@param selected table<string, boolean>
---@return string[]
local function rowList(data, selected)
	local rows = {}
	for _, row in ipairs(data.rows) do
		local item = {}
		for k, value in ipairs(row) do
			if selected[data.headers[k]] then
				local lv = luaValue(value)
				if lv then
					item[#item + 1] = lv
				end
			end
		end
		if #item > 0 then
			rows[#rows + 1] = "{" .. concat(item, ",") .. "}"
		end
	end
	return rows
end

---Writes the db file, which hands its tables to the library.
---@param outfile string
---@param libMinor? number The `MINOR` in `TaxiTimerLib.lua`.
function Parser:write(outfile, libMinor)
	local lua = {}
	lua[#lua + 1] = 'local MAJOR, MINOR = "' .. LIB_NAME .. '", ' .. (libMinor or 1) .. '\r\nlocal lib = LibStub(MAJOR, true)\r\nif not lib then return end\r\n\r\nlocal db = {} ---@class ' .. LIB_NAME .. '_DB\r\nlocal F'
	io.write(format("Writing lua file for %s...\n", self.client))

	local items = {} ---@type table<string, string[]>
	local networks = {} ---@type string[]
	for _, name in ipairs(FILES) do
		local data = self.db[name]
		if data and name == "taxinodes" then
			local shown
			data, shown = deriveNodes(data, self.client)
			for _, network in ipairs(self.db.taxipath and findNetworks(self.db.taxinodes, self.db.taxipath, shown) or {}) do
				networks[#networks + 1] = format("\t[%d] = {%s}, -- %s", network.id, concat(network.nodes, ","), network.name)
			end
		end
		if data then
			local selected = FIELDS[name]
			local list = fieldList(data.headers, selected)
			local upper = name:upper()
			lua[#lua + 1] = "\r\n" .. annotation(upper, false) .. "db." .. upper .. " = {\r\n\t" .. list .. (list ~= "" and "," or "-- TODO") .. "\r\n}"
			if name == "taxinodes" then
				local flags = {}
				for _, flag in ipairs(NODE_FLAGS) do
					flags[#flags + 1] = flag[1] .. " = " .. flag[2] .. ","
				end
				lua[#lua + 1] = "\r\n---@class " .. LIB_NAME .. "_TaxiNodeFlagsStruct\r\ndb.TAXINODEFLAGS = {\r\n\t" .. concat(flags, "\r\n\t") .. "\r\n}"
			end
			items[name] = rowList(data, selected)
		end
	end

	for _, name in ipairs(FILES) do
		local rows = items[name]
		if rows and #rows > 0 then
			lua[#lua + 1] = "\r\n" .. annotation(name:upper(), true) .. "db." .. name .. " = {}"
			local chunk = 0
			for first = 1, #rows, ROWS_PER_CHUNK do
				chunk = chunk + 1
				local last = math.min(first + ROWS_PER_CHUNK - 1, #rows)
				lua[#lua + 1] = "F = function() db." .. name .. "[" .. chunk .. "] = {" .. concat(rows, ",", first, last) .. "} end F() F = nil"
			end
		end
	end

	lua[#lua + 1] = "\r\n-- The taxi nodes of each isolated network.\r\n---@type table<number, number[]>\r\ndb.taxinetworks = {" .. (#networks > 0 and "\r\n" .. concat(networks, "\r\n") .. "\r\n" or "") .. "}"

	local file = assert(io.open(outfile, "wb"))
	file:write(concat(lua, "\r\n"), "\r\n\r\n---@diagnostic expect-next-line: deprecated\r\nlib.SetDatabase(db, MINOR)\r\n")
	file:close()
end

--
-- MARK: The svg files
--

-- the drawing is in its own file
dofile(scriptDir .. "/src/taxiparser/svg.lua")(Parser, { csv = csv, util = util, alliance = TAXI_NODE_ALLIANCE, horde = TAXI_NODE_HORDE })

return taxiparser
