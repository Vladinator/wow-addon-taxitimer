-- Runs the code that lists the flights that would settle what the suggestions wait for, on suggestions and routes made up for it.
local ROOT = (TAXITIMER_ROOT or ".") .. "/"

local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1 print("FAILED: " .. what) end
end

local util = dofile(ROOT .. "scripts/src/shared/util.lua")
local ctx = { util = util, dir = ROOT .. "scripts", dataDir = ROOT .. "scripts/data", root = ROOT }
local todo = dofile(ROOT .. "scripts/src/analysis/todo.lua")(ctx)

local data = { client = "mainline", pathEnds = { [7] = { from = 2, to = 3 }, [8] = { from = 5, to = 6 } }, nodeName = function(id) return "node" .. id end, canLand = function(id) return id ~= 9 end, pathName = function(path) return "path" .. path end }
local function flights(routes)
  local list = {}
  for i, route in ipairs(routes) do
    list[i] = { index = i, record = { route = route }, data = data }
  end
  return list
end
local function route(item)
  return item and item.route and table.concat(item.route, ",") or nil
end

local against = "    add to PATH_SPEEDS:    [7] = { [1] = 30 }, -- a path (flight 2) (not sure about this one: flight 1 (a route) would be further off with it)"

-- a change a flight disagrees with: the shortest part of its route with the path in it that is not flown
do
  local items = todo.list(flights({ { 1, 2, 3, 4 }, { 2, 3 } }), { against }, {})
  check(#items == 1 and items[1].key == "PATH_SPEEDS [7]" and route(items[1]) == "1,2,3", "the path with one more taxi node of the route, as the path alone is flown")
  items = todo.list(flights({ { 1, 2, 3, 4 }, { 2, 3 }, { 1, 2, 3 } }), { against }, {})
  check(route(items[1]) == "2,3,4", "the next part once that one is flown, not the same again")
  items = todo.list(flights({ { 1, 2, 3, 4 }, { 2, 3 }, { 1, 2, 3 }, { 2, 3, 4 } }), { against }, {})
  check(#items == 1 and items[1].route == nil, "and no flight when every part is flown, as the whole route again shows nothing new")
  items = todo.list(flights({ { 1, 2, 3, 4 } }), { against }, {})
  check(route(items[1]) == "2,3", "the path alone where no flight flew only that")
end

-- a taxi node that is only passed is not where a route starts or ends
do
  local passed = "    add to PATH_SPEEDS:    [6] = { [1] = 30 }, -- a path (flight 2) (not sure about this one: flight 1 (a route) would be further off with it)"
  data.pathEnds[6] = { from = 9, to = 3 }
  local items = todo.list(flights({ { 1, 2, 9, 3, 4 } }), { passed }, {})
  check(route(items[1]) == "2,9,3", "the part that starts at a taxi node a flight can start at")
  items = todo.list(flights({ { 2, 9, 3 } }), { passed }, {})
  check(#items == 1 and items[1].route == nil, "and no flight where the only part left starts at one that is only passed")
end

-- where the change is right about its own path the flight is off on another: that one alone, or nothing where it is flown
do
  local right = against:gsub("%)$", "; it is right about its own path there, path 8 is what that flight is off for)")
  local items = todo.list(flights({ { 2, 3, 5, 6 } }), { right }, {})
  check(route(items[1]) == "5,6", "the path the flight is off on, alone")
  items = todo.list(flights({ { 2, 3, 5, 6 }, { 5, 6 } }), { right }, {})
  check(#items == 1 and items[1].route == nil, "and no flight where it is flown alone")
  local own = against:gsub("%)$", "; its own path is further off with it on that flight)")
  items = todo.list(flights({ { 1, 2, 3, 4 } }), { own }, {})
  check(#items == 1 and items[1].route == nil, "no flight where the change is off on its own path")
end

-- a suggestion that is written asks for nothing
do
  local items = todo.list(flights({ { 1, 2, 3, 4 } }), { "    add to PATH_SPEEDS:    [7] = { [1] = 30 }, -- a path (flight 1)" }, {})
  check(#items == 0, "nothing for a suggestion that is written")
end

-- a speed of a taxi node that can be the speed of its paths: a route from it past another taxi node
do
  local line = "    add to NODE_SPEEDS:    [2] = 35, -- a taxi node (no flight from this taxi node went on past another, fly one that does)"
  local items = todo.list(flights({ { 1, 2, 3, 4 }, { 2, 3 } }), { line }, {})
  check(route(items[1]) == "2,3,4", "a route from the taxi node that a flight through it shows")
  items = todo.list(flights({ { 2, 3 } }), { line }, {})
  check(#items == 1 and items[1].route == nil, "or what to look for where no flight shows one")
end

-- a path that was seen in part, unless a flight of only that path is recorded
do
  local note = "    path 8 (a path) looks 6 sec longer than the speeds of the taxi map give, but only 40% of it was seen in flight 1. Fly it again to see all of it"
  check(route(todo.list(flights({ { 4, 5, 6 } }), {}, { note })[1]) == "5,6", "the path on its own")
  check(#todo.list(flights({ { 4, 5, 6 }, { 5, 6 } }), {}, { note }) == 0, "not when it is flown on its own already")
end

-- the list is in an order to fly it in: a route that begins where the one before it ended, then one that begins in the zone it ended in
do
  local zones = { [1] = "A, East", [2] = "B, East", [3] = "C, West", [4] = "D, West", [5] = "E, East", [6] = "F, North" }
  local named = { client = "mainline", pathEnds = {}, nodeName = function(id) return zones[id] end }
  local parts = {}
  local shown, written = print, io.write
  print = function(text) parts[#parts + 1] = tostring(text) end
  io.write = function(...) parts[#parts + 1] = table.concat({ ... }) end
  todo.print({ { key = "a", route = { 1, 2 }, why = "x" }, { key = "b", route = { 6, 3 }, why = "x" }, { key = "c", route = { 4, 5 }, why = "x" }, { key = "d", route = { 2, 3 }, why = "x" } }, named)
  print, io.write = shown, written
  local out = table.concat(parts, "\n")
  check(out:find("1. A, East -> B, East", 1, true) ~= nil and out:find("2. B, East -> C, West", 1, true) ~= nil, "a route that begins where the one before it ended comes next")
  check(out:find("3. D, West -> E, East", 1, true) ~= nil, "then one that begins in the zone it ended in")
  check(out:find("4. F, North -> C, West", 1, true) ~= nil, "and the rest after them")
end

-- what is about less than a few seconds is not listed, only counted, unless all of it is asked for
do
  local items = todo.list(flights({ { 4, 5, 6 } }), {}, { "    path 8 (a path) is 2 sec longer than the speeds of the taxi map give, but flight 1 only flew points 3 to 8 of 10. Fly it on its own" })
  check(#items == 1 and items[1].seconds == 2, "an item has the seconds it is about")
  items[2] = { key = "big", route = { 1, 2 }, why = "x", seconds = 6 }
  items[3] = { key = "other", why = "not about seconds" }
  local function printed(all)
    local parts = {}
    local shown, written = print, io.write
    print = function(text) parts[#parts + 1] = tostring(text) end
    io.write = function(...) parts[#parts + 1] = table.concat({ ... }) end
    todo.print(items, data, all)
    print, io.write = shown, written
    return table.concat(parts, "\n")
  end
  local out = printed(false)
  check(out:find("big: x", 1, true) ~= nil and out:find("other: not about seconds", 1, true) ~= nil and out:find("path 8:", 1, true) == nil, "the ones about more and the ones not about seconds are listed, the small one is not")
  check(out:find("1 more is about less than 3 sec and not listed", 1, true) ~= nil, "but it is counted")
  out = printed(true)
  check(out:find("path 8: only a part of the path was seen", 1, true) ~= nil and out:find("not listed", 1, true) == nil, "and listed when all of it is asked for")
end


-- a taxi node its flights take off and land away from is one the taxi data is out of date for
do
  local outdated = dofile(ROOT .. "scripts/src/analysis/outdated.lua")(ctx)
  local where = { client = "classic", points = { [1] = { x = 0, y = 0 }, [2] = { x = 1000, y = 0 }, [3] = { x = 2000, y = 0 } }, nodeName = function(id) return "node" .. id end }
  local function flight(index, route, points, first, last, more)
    local a = { index = index, jumpTime = 0, record = { route = route, points = points }, track = { { x = first, y = 0 }, { x = last, y = 0 } }, data = where }
    for key, value in pairs(more or {}) do a[key] = value end
    return a
  end
  local items = outdated({ flight(1, { 10, 20 }, { 1, 2 }, 5, 1075), flight(2, { 20, 30 }, { 2, 3 }, 1070, 1995) })
  check(#items == 1 and items[1].key == "taxi node 20" and items[1].route == nil, "the taxi node both flights were away from is listed, not for a flight")
  check(items[1].why:find("70 to 75 yd", 1, true) ~= nil and items[1].why:find("csv_classic", 1, true) ~= nil, "with how far and the folder of the csv files")
  items = outdated({ flight(1, { 10, 20 }, { 1, 2 }, 5, 1075), flight(2, { 20, 30 }, { 2, 3 }, 1005, 1995) })
  check(#items == 0, "not where another flight was where the data has it")
  items = outdated({ flight(1, { 10, 20 }, { 1, 2 }, 5, 1075) })
  check(#items == 0, "nor from one flight")
  items = outdated({ flight(1, { 10, 20 }, { 1, 2 }, 5, 1075), flight(2, { 20, 30 }, { 2, 3 }, 1070, 1995, { jumpTime = 2 }) })
  check(#items == 0, "and a flight that was loading another map does not count")
end

print(failures == 0 and "all good" or (failures .. " checks failed"))
return failures
