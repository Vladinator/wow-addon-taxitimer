-- The flights that would settle what the suggestions wait for, and what became of the ones that were listed the last time.
-- A route that is recorded shows nothing new when it is flown again, so each one listed is a route no flight has flown, between taxi nodes a flight can start and end at.
-- For a change a flight disagrees with it is the path that flight is off on where the change is right about its own, and else the shortest part of that flight's route with the path or taxi node in it.

---A flight to fly, or what waits where no flight can tell.
---@class TodoItem
---@field key string What it settles, the table and the entry.
---@field route? number[] The taxi nodes to fly, nothing where every route that could tell is recorded.
---@field why string
---@field seconds? number The seconds it is about, nothing where it is not about seconds.

---@class Todo
---@field list fun(analyses: FlightAnalysis[], lines: string[], notes: string[]): TodoItem[]
---@field print fun(items: TodoItem[], data: TaxiData, all?: boolean)
---@field since fun(client: string, items: TodoItem[], analyses: FlightAnalysis[])

local MIN_SECONDS = 3 -- seconds an item has to be about to be listed, less is hardly more than the samples of a flight can tell and not worth a flight

---@param ctx AnalysisContext
---@return Todo
return function(ctx)
	local util = ctx.util
	local printf = util.printf
	local format, concat = string.format, table.concat
	local max, min = math.max, math.min
	local held = dofile(ctx.dir .. "/src/analysis/held.lua")
	local savedPath = ctx.dataDir .. "/todo.lua"

	local todo = {}

	-- the routes that are recorded, with the flight that flew each
	---@param analyses FlightAnalysis[]
	---@return table<string, number>
	local function recordedRoutes(analyses)
		local recorded = {} ---@type table<string, number>
		for _, a in ipairs(analyses) do
			if not a.incomplete and a.record.route then
				local key = concat(a.record.route, ",")
				recorded[key] = recorded[key] or a.index
			end
		end
		return recorded
	end

	-- the parts of a route that have the taxi nodes from `first` to `last` of it in them, the shortest first and not the route itself
	---@param route number[]
	---@param first number
	---@param last number
	---@return number[][]
	local function partsOf(route, first, last)
		local parts = {} ---@type number[][]
		for length = last - first + 1, #route - 1 do
			for start = max(1, last - length + 1), min(first, #route - length + 1) do
				local part = {} ---@type number[]
				for i = start, start + length - 1 do
					part[#part + 1] = route[i]
				end
				parts[#parts + 1] = part
			end
		end
		return parts
	end

	-- where the taxi nodes are in a route, one after the other
	---@param route number[]
	---@param nodes number[]
	---@return number? first
	local function find(route, nodes)
		for i = 1, #route - #nodes + 1 do
			local same = true
			for k, node in ipairs(nodes) do
				same = same and route[i + k - 1] == node
			end
			if same then
				return i
			end
		end
	end

	-- the first of the routes that no flight has flown and that can be: a flight does not start or end at a taxi node that is only passed
	---@param data TaxiData
	---@param routes number[][]
	---@param recorded table<string, number>
	---@return number[]?
	local function notFlown(data, routes, recorded)
		for _, route in ipairs(routes) do
			if not recorded[concat(route, ",")] and data.canLand(route[1]) and data.canLand(route[#route]) then
				return route
			end
		end
	end

	-- the taxi nodes an entry is about, one after the other as they are flown
	---@param data TaxiData
	---@param name string The table.
	---@param line string
	---@return number[]?
	local function nodesOf(data, name, line)
		local key = tonumber(line:match(name .. ":%s+%[(%d+)%]"))
		if not key then
			return
		end
		if name == "PATH_SPEEDS" or name == "PATH_RAMPS" then
			local ends = data.pathEnds[key]
			return ends and { ends.from, ends.to } or nil
		end
		local from, to = line:match("%[%d+%] = { %[(%d+)%] = { %[(%d+)%] = ")
		if from and to then
			return { tonumber(from), key, tonumber(to) }
		end
		return { key }
	end

	-- What the suggestions wait for, with the flight that would tell.
	---@param analyses FlightAnalysis[] The flights of one game.
	---@param lines string[] The suggestions, as they were settled.
	---@param notes string[] What was said about the paths that are not suggested.
	---@return TodoItem[]
	function todo.list(analyses, lines, notes)
		local items = {} ---@type TodoItem[]
		local data = analyses[1].data
		local recorded = recordedRoutes(analyses)

		for _, line in ipairs(lines) do
			local listed = #items
			local name = line:match("([A-Z_]+):%s+%[%d+%]")
			local nodes = name and nodesOf(data, name, line)
			local key = name and format("%s %s", name, line:match(":%s+(%[%d+%])"))
			local against = tonumber(line:match(held.WORSE .. ": flight (%d+) "))
			local other = tonumber(line:match((held.OTHER:gsub("%%d", "(%%d+)"))))
			local otherEnds = other and data.pathEnds[other]
			if key and against and line:find(held.OWN, 1, true) then
				-- what was flown alone on the path is not what a flight through it flies
				items[#items + 1] = { key = key, why = format("flight %d passes through and is further off on that very path with it, so what was seen is of taking off or landing there and it is for the analysis to tell them apart", against) }
			elseif key and against and other and otherEnds then
				-- the change is right, and the flight is off on another path: that one flown alone tells what it is
				local route = notFlown(data, { { otherEnds.from, otherEnds.to } }, recorded)
				items[#items + 1] = {
					key = key,
					route = route,
					why = route and format("it is right about its own path on flight %d, which is off on this one (path %d) that is not flown alone", against, other)
						or format("it is right about its own path on flight %d, which is off on path %d (%s): that is flown alone or can not be, so it is for the analysis to tell why it is flown another way there", against, other, data.pathName(other) or "?"),
				}
			elseif name and nodes and key and against then
				-- a flight is further off with it: the part of its route that has the least else in it
				local routes = { nodes }
				for _, a in ipairs(analyses) do
					local at = a.index == against and a.record.route and find(a.record.route, nodes)
					if at then
						routes = partsOf(a.record.route, at, at + #nodes - 1)
						break
					end
				end
				local route = #nodes > 1 and notFlown(data, routes, recorded) or nil
				items[#items + 1] = {
					key = key,
					route = route,
					why = route and format("flight %d is further off with it, this is the shortest part of its route that is not flown", against)
						or format("flight %d is further off with it and every shorter part of its route is flown or has an end that is only passed, so no flight can tell and it is for the analysis to", against),
				}
			elseif name == "NODE_SPEEDS" and nodes and key and line:find(held.NO_ONWARD, 1, true) then
				-- a route from the taxi node that goes on past another, which a flight through it shows there is
				local routes = {} ---@type number[][]
				for _, a in ipairs(analyses) do
					local at = a.record.route and find(a.record.route, nodes)
					if at and a.record.route[at + 2] then
						routes[#routes + 1] = { a.record.route[at], a.record.route[at + 1], a.record.route[at + 2] }
					end
				end
				local route = notFlown(data, routes, recorded)
				items[#items + 1] = {
					key = key,
					route = route,
					why = route and "tells if the speed is of the taxi node or of its paths" or "any flight from it that goes on past another taxi node tells if the speed is of the taxi node or of its paths",
				}
			end
			if #items > listed then
				-- what the suggestion says the flights are off by, or closer with it
				items[#items].seconds = tonumber((line:match("%-%-(.*)$") or ""):match("([%d%.]+) sec"))
			end
		end

		-- a path that was only seen in part
		for _, note in ipairs(notes) do
			local path = note:find("Fly it", 1, true) and tonumber(note:match("path (%d+) %("))
			local ends = path and data.pathEnds[path]
			if path and ends and notFlown(data, { { ends.from, ends.to } }, recorded) then
				items[#items + 1] = { key = format("path %d", path), route = { ends.from, ends.to }, why = "only a part of the path was seen", seconds = tonumber(note:match(" is ([%d%.]+) sec")) }
			end
		end
		return items
	end

	---@param data TaxiData
	---@param route number[]
	---@return string
	local function routeName(data, route)
		local names = {} ---@type string[]
		for i, node in ipairs(route) do
			names[i] = data.nodeName(node)
		end
		return concat(names, " -> ")
	end

	-- the zone a taxi node is in, which its name ends with
	---@param data TaxiData
	---@param node number
	---@return string
	local function zoneOf(data, node)
		local name = data.nodeName(node)
		return name:match(", ([^,]+)$") or name
	end

	-- The routes in an order to fly them in: one that begins where the one before it ended comes next, then one that begins in the zone it ended in.
	---@param data TaxiData
	---@param routes number[][]
	---@return number[][]
	local function inFlyingOrder(data, routes)
		local left, ordered = {}, {} ---@type number[][], number[][]
		for i, route in ipairs(routes) do
			left[i] = route
		end
		while #left > 0 do
			local last = ordered[#ordered]
			local at = last and last[#last]
			local pick, rank = 1, 0
			for i, route in ipairs(left) do
				local fits = at and ((route[1] == at and 2) or (zoneOf(data, route[1]) == zoneOf(data, at) and 1)) or 0
				if fits > rank then
					pick, rank = i, fits
				end
			end
			ordered[#ordered + 1] = table.remove(left, pick)
		end
		return ordered
	end

	---@param items TodoItem[]
	---@param data TaxiData
	---@param all? boolean If the ones that are about less than a few seconds are listed too.
	function todo.print(items, data, all)
		local routes, toFly, rest = {}, {}, {} ---@type table<string, string[]>, number[][], TodoItem[]
		local small = 0
		for _, item in ipairs(items) do
			if not all and item.seconds and item.seconds < MIN_SECONDS then
				small = small + 1
			elseif item.route then
				local name = routeName(data, item.route)
				if not routes[name] then
					routes[name] = {}
					toFly[#toFly + 1] = item.route
				end
				routes[name][#routes[name] + 1] = format("%s: %s", item.key, item.why)
			else
				rest[#rest + 1] = item
			end
		end
		printf("\nFlights that would settle something for %s (none of them is recorded yet, flying a recorded route again shows nothing new)\n", data.client)
		if #toFly == 0 then
			print("  none")
		end
		for i, route in ipairs(inFlyingOrder(data, toFly)) do
			local name = routeName(data, route)
			printf("  %d. %s\n       %s\n", i, name, concat(routes[name], "\n       "))
		end
		if #rest > 0 then
			print("  not for a flight")
			for _, item in ipairs(rest) do
				printf("       %s: %s\n", item.key, item.why)
			end
		end
		if small > 0 then
			printf("  %d more %s about less than %d sec and not listed, --todo-all lists %s\n", small, small == 1 and "is" or "are", MIN_SECONDS, small == 1 and "it" or "them")
		end
	end

	-- Says what became of the flights that were listed the last time, and keeps the ones that are listed now.
	---@param client string
	---@param items TodoItem[]
	---@param analyses FlightAnalysis[] The flights of the game.
	function todo.since(client, items, analyses)
		local chunk = ctx.shim.loadfile(savedPath, {})
		local saved = chunk and chunk() or {} ---@type table<string, { key: string, route: string }[]>
		local open = {} ---@type table<string, TodoItem>
		for _, item in ipairs(items) do
			open[item.key] = item
		end
		local recorded = recordedRoutes(analyses)
		local said = false
		for _, was in ipairs(saved[client] or {}) do
			local flight = recorded[was.route]
			local what = not open[was.key] and "is settled"
				or flight and format("is not settled by flight %d that flew the route listed for it, %s", flight, open[was.key].route and "so another route is listed now" or "and no other flight would tell")
			if what then
				if not said then
					print("  since the last time")
					said = true
				end
				printf("       %s %s\n", was.key, what)
			end
		end
		saved[client] = {}
		for _, item in ipairs(items) do
			if item.route then
				saved[client][#saved[client] + 1] = { key = item.key, route = concat(item.route, ",") }
			end
		end
		local out = { "-- What the analysis waits for a flight on, kept by `analyze.lua --apply` to say what the flights since then settled.", "return {" }
		for _, name in ipairs(util.keys(saved)) do
			out[#out + 1] = format("\t%s = {", name)
			for _, item in ipairs(saved[name]) do
				out[#out + 1] = format("\t\t{ key = %q, route = %q },", item.key, item.route)
			end
			out[#out + 1] = "\t},"
		end
		out[#out + 1] = "}"
		local file = assert(io.open(savedPath, "wb"))
		file:write(concat(out, "\n"), "\n")
		file:close()
	end

	return todo
end
