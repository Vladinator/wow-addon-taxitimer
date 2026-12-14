-- Small helpers the scripts share.

---Lists of values by key, in the order the keys were added.
---@class AnalysisGroups
---@field order string[]
---@field byKey table<string, any[]>

---@class ScriptsUtil
local util = {}

---@type number
util.INF = math.huge

local floor, abs, sqrt = math.floor, math.abs, math.sqrt

---@param dx number
---@param dy number
---@return number
function util.hypot(dx, dy)
	return sqrt(dx * dx + dy * dy)
end

---Halves round away from zero.
---@param value number
---@param decimals? number
---@return number
function util.round(value, decimals)
	local mult = 10 ^ (decimals or 0)
	if value < 0 then
		return -floor(-value * mult + 0.5) / mult
	end
	return floor(value * mult + 0.5) / mult
end

---In rising order, or the order of `cmp`.
---@generic K
---@param t table<K, any>
---@param cmp? fun(a: K, b: K): boolean
---@return K[]
function util.keys(t, cmp)
	local keys = {}
	for key in pairs(t) do
		keys[#keys + 1] = key
	end
	table.sort(keys, cmp)
	return keys
end

---The value that has half of the total weight below it.
---@param weights table<number, number> `weights[value] = weight`
---@return number?
function util.weightedMedian(weights)
	local keys = util.keys(weights)
	if #keys == 0 then
		return nil
	end
	local total = 0
	for _, weight in pairs(weights) do
		total = total + weight
	end
	local half, sum = total / 2, 0
	for _, value in ipairs(keys) do
		sum = sum + weights[value]
		if sum >= half then
			return value
		end
	end
end

---As `m:ss.s`.
---@param seconds number
---@return string
function util.clock(seconds)
	local sign = seconds < 0 and "-" or ""
	seconds = abs(seconds)
	return string.format("%s%d:%04.1f", sign, floor(seconds / 60), math.fmod(seconds, 60))
end

---@param seconds number
---@return string
function util.signed(seconds)
	return string.format("%+.1f", seconds)
end

---The lower of the two middle values for an even count. Sorts `values`.
---@param values number[]
---@return number
function util.median(values)
	table.sort(values)
	return values[floor((#values + 1) / 2)]
end

---`flag` is a single bit.
---@param flags number
---@param flag number
---@return boolean
function util.hasFlag(flags, flag)
	return flags % (flag * 2) >= flag
end

---@param format string
---@param ... any
function util.printf(format, ...)
	io.write(string.format(format, ...))
end

---@param format string
---@param ... any
function util.warn(format, ...)
	io.stderr:write(string.format(format, ...), "\n")
end

---@return AnalysisGroups
function util.newGroups()
	return { order = {}, byKey = {} }
end

---@param groups AnalysisGroups
---@param key string
---@param value any
function util.addToGroup(groups, key, value)
	local list = groups.byKey[key]
	if not list then
		list = {}
		groups.byKey[key] = list
		groups.order[#groups.order + 1] = key
	end
	list[#list + 1] = value
end

return util
