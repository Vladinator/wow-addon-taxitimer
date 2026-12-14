-- Loads the library of the addon (`libs/TaxiTimerLib`) outside of the game, in any Lua from 5.1 up.
-- Each load gets its own `LibStub`: loading a game leaves what was loaded for another alone.
-- The game-only files (`TaxiTimerLib-GameAPI.lua`, `core.lua`) are not loaded.

---@alias LuaChunk fun(...: any): any

---@class Shim
local shim = {}

--
-- MARK: Files
--

---`env` is the globals of the chunk (ours if nil). Lua 5.1 needs `loadstring` and `setfenv`, later ones `load`.
---@param text string
---@param name string Shown in errors.
---@param env? table
---@return LuaChunk? chunk
---@return string? error
function shim.load(text, name, env)
	if setfenv then
		local chunk, err = loadstring(text, name)
		if chunk and env then
			setfenv(chunk, env)
		end
		return chunk, err
	end
	if env then
		return load(text, name, "t", env)
	end
	return load(text, name, "t")
end

---@param path string
---@return string? text
---@return string? error
function shim.readfile(path)
	local file, err = io.open(path, "rb")
	if not file then
		return nil, err
	end
	local text = file:read("*a")
	file:close()
	return text
end

---@param path string
---@param env? table
---@return LuaChunk? chunk
---@return string? error
function shim.loadfile(path, env)
	local text, err = shim.readfile(path)
	if not text then
		return nil, err
	end
	return shim.load(text, "@" .. path, env)
end

---Names in rising order, none if there is no such folder.
---@param path string
---@return string[] names
function shim.listdir(path)
	local names = {} ---@type string[]
	local command
	if package.config:sub(1, 1) == "\\" then
		command = 'dir /b "' .. (path:gsub("/", "\\")) .. '" 2>nul'
	else
		command = 'ls -1 "' .. path .. '" 2>/dev/null'
	end
	local pipe = io.popen(command)
	if pipe then
		for line in pipe:lines() do
			local name = line:gsub("[\r\n]+$", "")
			if name ~= "" then
				names[#names + 1] = name
			end
		end
		pipe:close()
	end
	table.sort(names)
	return names
end

---The globals a saved variables file sets.
---@param path string
---@return table<string, any>? globals
---@return string? error
function shim.savedvariables(path)
	local globals = { inf = 1 / 0, nan = 0 / 0 } ---@type table<string, any>
	local chunk, err = shim.loadfile(path, globals)
	if not chunk then
		return nil, err
	end
	local ok, runErr = pcall(chunk)
	if not ok then
		return nil, tostring(runErr)
	end
	globals.inf, globals.nan = nil, nil
	return globals
end

--
-- MARK: The library
--

---@class ShimLibraryOptions
---@field sim? string Used instead of the one of the game.

---The lib registers itself in `_G`, so each load has its own.
---@return table<string, any>
local function newEnvironment()
	local env = setmetatable({}, { __index = _G }) ---@type table<string, any>
	env._G = env
	env.strmatch = string.match -- LibStub.lua uses it, the game has it
	-- the game has these as globals
	env.sqrt, env.min, env.max = math.sqrt, math.min, math.max
	return env
end

---The games the library is for (its `FLAVOR`), sorted.
---@param root string The folder of the addon.
---@return TaxiTimerLib-1.0_GameFlavor[]? flavors
---@return string? error
function shim.flavors(root)
	local env = newEnvironment()
	for _, name in ipairs({ "libs/LibStub/LibStub.lua", "libs/TaxiTimerLib/TaxiTimerLib.lua" }) do
		local chunk, err = shim.loadfile(root .. "/" .. name, env)
		if not chunk then
			return nil, err
		end
		local ok, runErr = pcall(chunk, "TaxiTimer", {})
		if not ok then
			return nil, tostring(runErr)
		end
	end
	local LibStub = env.LibStub ---@type { [string]: any, __call: function }?
	local lib = LibStub and LibStub("TaxiTimerLib-1.0", true) ---@type TaxiTimerLib-1.0?
	if not lib then
		return nil, "the files of the library did not make TaxiTimerLib-1.0"
	end
	local flavors = {} ---@type TaxiTimerLib-1.0_GameFlavor[]
	for _, flavor in pairs(lib.FLAVOR) do
		flavors[#flavors + 1] = flavor
	end
	table.sort(flavors)
	return flavors
end

---Loads the library with the db and sim of a game, in toc order.
---@param root string The folder of the addon.
---@param flavor TaxiTimerLib-1.0_GameFlavor
---@param options? ShimLibraryOptions
---@return TaxiTimerLib-1.0? lib
---@return string? error
function shim.library(root, flavor, options)
	options = options or {}

	local env = newEnvironment()

	local files = {
		"libs/LibStub/LibStub.lua",
		"libs/TaxiTimerLib/TaxiTimerLib.lua",
		"libs/TaxiTimerLib/db_" .. flavor .. ".lua",
		options.sim or ("libs/TaxiTimerLib/sim_" .. flavor .. ".lua"),
	}

	for i, name in ipairs(files) do
		local path = (options.sim and i == #files) and name or (root .. "/" .. name)
		local chunk, err = shim.loadfile(path, env)
		if not chunk then
			return nil, err
		end
		local ok, runErr = pcall(chunk, "TaxiTimer", {})
		if not ok then
			return nil, tostring(runErr)
		end
	end

	local LibStub = env.LibStub ---@type { [string]: any, __call: function }?
	local lib = LibStub and LibStub("TaxiTimerLib-1.0", true)
	if not lib then
		return nil, "the files of the library did not make TaxiTimerLib-1.0"
	end
	return lib
end

return shim
