-- The table of core.lua that says which flight a gossip option puts the player on (`GossipToFlightDB`): reading what is in it, and writing the options the flights of the players showed.

---A gossip option that is known to put the player on a flight, as it is written in the table.
---@class GossipDbEntry
---@field flavor TaxiTimerLib-1.0_GameFlavor The game the option is in.
---@field id number The gossip option.
---@field fromArea number The taxi map of the taxi node the flight starts at.
---@field from number
---@field toArea number
---@field to number
---@field comment string The names of the two taxi nodes.

local OPEN = "local GossipToFlightDB = {"

---@param ctx AnalysisContext
---@return { read: fun(path?: string): table<string, table<number, number[]>>, write: fun(entries: GossipDbEntry[], path?: string): number, file: string }
return function(ctx)
	local shim, util = ctx.shim, ctx.util
	local file = ctx.root .. "/core.lua"
	local format = string.format

	-- where the table is in the text of the file
	---@param text string
	---@return number? first The start of its first line.
	---@return number? last The end of its closing line.
	local function findTable(text)
		local first = text:find(OPEN, 1, true)
		if not first then
			return nil
		end
		local close = text:find("\n\t}\n", first, true)
		if not close then
			return nil
		end
		return first, close + 3
	end

	-- What is in the table by the game and the option.
	---@param path? string
	---@return table<string, table<number, number[]>>
	local function read(path)
		local text = shim.readfile(path or file)
		if not text then
			return {}
		end
		local first, last = findTable(text)
		if not first or not last then
			return {}
		end
		local source = text:sub(first, last):gsub("^local GossipToFlightDB =", "return")
		-- the games are named by `TTL.FLAVOR`, which is the name of each
		local flavors = setmetatable({}, { __index = function(_, name) return name end })
		local chunk = shim.load(source, "@GossipToFlightDB", { TTL = { FLAVOR = flavors } })
		local ok, db = pcall(chunk or function() end)
		return ok and type(db) == "table" and db or {}
	end

	---@param entry GossipDbEntry
	---@return string
	local function line(entry)
		return format("[%d] = { %d, %d, %d, %d }, -- %s", entry.id, entry.fromArea, entry.from, entry.toArea, entry.to, entry.comment)
	end

	-- Writes the options into the table, each in its place among the ones of its game, and returns how many were written.
	---@param entries GossipDbEntry[]
	---@param path? string
	---@return number written
	local function write(entries, path)
		local target = path or file
		local text = shim.readfile(target)
		if not text or #entries == 0 then
			return 0
		end
		local first, last = findTable(text)
		if not first or not last then
			return 0
		end
		local newline = text:find("\r\n", 1, true) and "\r\n" or "\n"
		local body = text:sub(first, last):gsub("\r\n", "\n")
		local lines = {} ---@type string[]
		for l in body:gmatch("(.-)\n") do
			lines[#lines + 1] = l
		end
		local written = 0
		for _, entry in ipairs(entries) do
			local open = format("\t\t[TTL.FLAVOR.%s] = {", entry.flavor)
			local at ---@type number?
			for i, l in ipairs(lines) do
				if l == open then
					at = i
					break
				end
			end
			if not at then
				-- the game has none yet, so it gets a table of its own at the end
				local close = #lines
				table.insert(lines, close, open)
				table.insert(lines, close + 1, "\t\t},")
				at = close
			end
			-- among the lines of the game, before the first option that comes later
			local place ---@type number|false|nil
			local i = at + 1
			while lines[i] and lines[i] ~= "\t\t}," do
				local id = tonumber(lines[i]:match("^\t\t\t%[(%d+)%] = "))
				if id == entry.id then
					place = false
					break
				elseif id and id > entry.id and not place then
					place = i
				end
				i = i + 1
			end
			if place ~= false then
				table.insert(lines, place or i, "\t\t\t" .. line(entry))
				written = written + 1
			end
		end
		if written == 0 then
			return 0
		end
		local out = table.concat(lines, "\n") .. "\n"
		local result = text:sub(1, first - 1) .. out:gsub("\n", newline) .. text:sub(last + 1)
		local handle = io.open(target, "wb")
		if not handle then
			util.warn("unable to write %s", target)
			return 0
		end
		handle:write(result)
		handle:close()
		return written
	end

	return { read = read, write = write, file = file }
end
