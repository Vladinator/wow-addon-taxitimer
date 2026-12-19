-- Merges a newer csv file of the taxi data into ours, for `update_csv.lua`.
-- Rows that did not change keep their text, so only what the game changed shows in a diff.

---@param scriptDir string The scripts folder.
---@return CsvUpdate
return function(scriptDir)
	local csv = dofile(scriptDir .. "/src/shared/csv.lua") ---@type Csv

	---@class CsvUpdateStats
	---@field added number
	---@field removed number
	---@field changed number
	---@field same number

	---@class CsvUpdate
	local update = {}

	-- the archive writes `Pos[0]`, we read `Pos_0`
	---@param header string
	---@return string
	local function columnName(header)
		return (header:gsub("%[(%d+)%]", "_%1"))
	end

	-- the same number written to fewer digits is the same value
	---@param a string
	---@param b string
	---@return boolean
	local function same(a, b)
		if a == b then
			return true
		end
		local x, y = tonumber(a), tonumber(b)
		return x ~= nil and y ~= nil and math.abs(x - y) <= 1e-6 * math.max(1, math.abs(x))
	end

	---@param text string
	---@return string[] lines Without empty ones.
	---@return string newline
	local function linesOf(text)
		local newline = text:find("\r\n", 1, true) and "\r\n" or "\n"
		local lines = {} ---@type string[]
		for rawLine in (text .. "\n"):gmatch("([^\n]*)\n") do
			local line = rawLine:gsub("\r$", "")
			if line ~= "" then
				lines[#lines + 1] = line
			end
		end
		return lines, newline
	end

	---@param fields string[]
	---@return string
	local function lineOf(fields)
		local out = {} ---@type string[]
		for i, field in ipairs(fields) do
			out[i] = field:find('[,"\n]') and ('"' .. field:gsub('"', '""') .. '"') or field
		end
		return table.concat(out, ",")
	end

	---Returns the newer file as ours writes it, or nil and why not.
	---@param ours string The text of our csv file.
	---@param theirs string The text of the newer one.
	---@return string? text
	---@return CsvUpdateStats|string stats Or why it is not merged.
	function update.merge(ours, theirs)
		local ourLines, newline = linesOf(ours)
		local theirRows = csv.parse(theirs)
		local ourHeaders = csv.splitLine(ourLines[1] or "")
		local theirHeaders = table.remove(theirRows, 1) or {}
		if #ourHeaders ~= #theirHeaders then
			return nil, "the columns are not the same"
		end
		for i, header in ipairs(theirHeaders) do
			if columnName(header) ~= ourHeaders[i] then
				return nil, "the columns are not the same"
			end
		end
		local idColumn
		for i, header in ipairs(ourHeaders) do
			if header == "ID" then
				idColumn = i
			end
		end
		if not idColumn then
			return nil, "there is no ID column"
		end
		local ourRows = {} ---@type table<string, { line: string, fields: string[] }>
		for i = 2, #ourLines do
			local fields = csv.splitLine(ourLines[i])
			ourRows[fields[idColumn]] = { line = ourLines[i], fields = fields }
		end
		local stats = { added = 0, removed = 0, changed = 0, same = 0 }
		local out, seen = { ourLines[1] }, {} ---@type string[], table<string, boolean>
		for _, fields in ipairs(theirRows) do
			local id = fields[idColumn]
			local our = ourRows[id]
			seen[id] = true
			local equal = our ~= nil and #our.fields == #fields
			for i = 1, equal and #fields or 0 do
				equal = equal and same(our.fields[i], fields[i])
			end
			if equal and our then
				stats.same = stats.same + 1
				out[#out + 1] = our.line
			else
				stats[our and "changed" or "added"] = stats[our and "changed" or "added"] + 1
				out[#out + 1] = lineOf(fields)
			end
		end
		for id in pairs(ourRows) do
			if not seen[id] then
				stats.removed = stats.removed + 1
			end
		end
		return table.concat(out, newline) .. newline, stats
	end

	return update
end
