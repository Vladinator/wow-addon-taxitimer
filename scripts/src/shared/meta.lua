---@meta

-- Declares the Lua the scripts use that the addon settings leave out (files, os, loading), for any Lua version.
-- Only for the language server, nothing runs it.

---The script itself is `arg[0]`.
---@type string[]
arg = {}

---@param filename? string
---@return any ...
function dofile(filename) end

---`mode` and `env` are not in Lua 5.1.
---@param chunk string|fun(): string?
---@param chunkname? string
---@param mode? string `"t"` for text.
---@param env? table The globals of the chunk.
---@return (fun(...: any): any ...)? chunk
---@return string? errorMessage
function load(chunk, chunkname, mode, env) end

---Only in Lua 5.1 (and LuaJIT).
---@param chunk string
---@param chunkname? string
---@return (fun(...: any): any ...)? chunk
---@return string? errorMessage
function loadstring(chunk, chunkname) end

---Only in Lua 5.1 (and LuaJIT).
---@param f function|integer
---@param env table
---@return function
function setfenv(f, env) end

---@class iolib
io = {}

io.stderr = {}

---@param ... string
function io.write(...) end

---@param ... string
function io.stderr:write(...) end

---@class iofile
---@field public close fun(self: iofile)
---@field public read fun(self: iofile, data: string)
---@field public write fun(self: iofile, ...: string)
---@field public lines fun(self: iofile): fun(): string

---@param name string
---@param mode string
---@return iofile
function io.open(name, mode) end

---@param command string
---@param mode? string
---@return iofile?
function io.popen(command, mode) end

---@class oslib
os = {}

---@param code? integer|boolean
---@param close? boolean
function os.exit(code, close) end

---@param format? string
---@param time? integer
---@return string|table
function os.date(format, time) end

---@param filename string
---@return boolean? ok
---@return string? errorMessage
function os.remove(filename) end

---@return string name
function os.tmpname() end

---@param command? string
---@return boolean? ok
---@return string? how
---@return integer? code
function os.execute(command) end

---@class packagelib
---@field config string The first character separates folders (`\` in Windows).
package = {}
