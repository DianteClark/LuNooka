-- Runs game code safely: no files, no os, no love; a guard that stops
-- loops that never end; and errors that remember where in the game's
-- code they happened.
local sandbox = {}

local getinfo, sethook = debug.getinfo, debug.sethook
local clock = love and love.timer and love.timer.getTime or os.clock

sandbox.TOO_LONG = "LUNOOKA_TOO_LONG"

-- The plain Lua that game code may use.
function sandbox.builtins()
  local function copy(t)
    local c = {}
    for k, v in pairs(t) do c[k] = v end
    return c
  end
  return {
    assert = assert, error = error, ipairs = ipairs, next = next, pairs = pairs,
    pcall = pcall, select = select, tonumber = tonumber, tostring = tostring,
    type = type, unpack = unpack, rawequal = rawequal, rawget = rawget, rawset = rawset,
    setmetatable = setmetatable, getmetatable = getmetatable,
    math = copy(math), string = copy(string), table = copy(table),
  }
end

-- Turns source text into a function, or nil and the error message.
function sandbox.compile(text, name)
  text = tostring(text or "")
  if text:byte(1) == 27 then return nil, name .. ":1: this file isn't code" end
  local fn, err = loadstring(text, "=" .. name)
  if not fn then return nil, err end
  -- Compiled (JIT) loops don't check the guard, so game code stays interpreted.
  if jit then jit.off(fn, true) end
  return fn
end

-- ------------------------------------------------------------ guard ---

local deadline = nil

local function hook()
  if deadline and clock() > deadline then
    deadline = nil
    error(sandbox.TOO_LONG, 2)
  end
end

-- Everything between begin() and finish() must take less than `limit` seconds.
function sandbox.begin(limit)
  deadline = clock() + (limit or 1)
  sethook(hook, "", 1000)
end

function sandbox.finish()
  deadline = nil
  sethook()
end

-- -------------------------------------------------------------- calls ---

-- Which game file and line we were in when something went wrong.
-- `names` holds the game's object names: { Basket = true, ... }.
local function locate(names)
  for level = 3, 40 do
    local info = getinfo(level, "Sl")
    if not info then break end
    local src = info.source or ""
    if src:sub(1, 1) == "=" and names[src:sub(2)] and info.currentline and info.currentline > 0 then
      return src:sub(2), info.currentline
    end
  end
end

-- Calls fn(...) and catches errors. Returns true, or false and an error
-- record { message, object, line }.
function sandbox.call(names, fn, ...)
  local where_object, where_line
  local function handler(e)
    where_object, where_line = locate(names)
    return e
  end
  local n = select("#", ...)
  local args = { ... }
  local ok, err = xpcall(function() return fn(unpack(args, 1, n)) end, handler)
  if ok then return true end
  local msg = type(err) == "string" and err or tostring(err)
  local obj, line, rest = msg:match("^([%w_]+):(%d+): (.*)$")
  if obj and names[obj] then
    return false, { message = rest, object = obj, line = tonumber(line), raw = msg }
  end
  -- The message points into LuNooka itself: blame the game line that called it.
  rest = msg:gsub("^[^:]*%.lua:%d+: ", "")
  return false, { message = rest, object = where_object, line = where_line, raw = msg }
end

return sandbox
