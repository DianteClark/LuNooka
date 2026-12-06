-- Lua tables to readable text and back. Used for projects and settings.
--
--   local text = serialize.encode({ name = "Fruit Drop", size = { 128, 128 } })
--   local t, err = serialize.decode(text)
--
-- Decoding runs the text with no access to anything (no functions, no
-- globals), so a damaged or hostile file can't do harm.
local serialize = {}

local KEYWORDS = {}
for w in ("and break do else elseif end false for function goto if in local nil not or repeat return then true until while")
  :gmatch("%S+") do KEYWORDS[w] = true end

local function is_identifier(k)
  return type(k) == "string" and k:match("^[%a_][%w_]*$") ~= nil and not KEYWORDS[k]
end

local function sorted_keys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return ta < tb end
    if ta == "number" or ta == "string" then return a < b end
    return tostring(a) < tostring(b)
  end)
  return keys
end

local function number_text(n)
  if n ~= n then return "0/0" end
  if n == math.huge then return "math.huge" end
  if n == -math.huge then return "-math.huge" end
  if n == math.floor(n) and math.abs(n) < 2 ^ 53 then return string.format("%d", n) end
  return string.format("%.17g", n)
end

local function encode_value(v, indent, seen, out)
  local tv = type(v)
  if tv == "string" then
    out[#out + 1] = string.format("%q", v):gsub("\\\n", "\\n")
  elseif tv == "number" then
    out[#out + 1] = number_text(v)
  elseif tv == "boolean" or tv == "nil" then
    out[#out + 1] = tostring(v)
  elseif tv == "table" then
    if seen[v] then error("serialize: a table contains itself") end
    seen[v] = true
    local n = #v
    local keys = sorted_keys(v)
    if next(v) == nil then
      out[#out + 1] = "{}"
    else
      local inner = indent .. "  "
      out[#out + 1] = "{\n"
      -- The list part first, in order, then the named part.
      for i = 1, n do
        out[#out + 1] = inner
        encode_value(v[i], inner, seen, out)
        out[#out + 1] = ",\n"
      end
      for _, k in ipairs(keys) do
        if not (type(k) == "number" and k >= 1 and k <= n and k == math.floor(k)) then
          out[#out + 1] = inner
          if is_identifier(k) then
            out[#out + 1] = k
          else
            out[#out + 1] = "["
            encode_value(k, inner, seen, out)
            out[#out + 1] = "]"
          end
          out[#out + 1] = " = "
          encode_value(v[k], inner, seen, out)
          out[#out + 1] = ",\n"
        end
      end
      out[#out + 1] = indent .. "}"
    end
    seen[v] = nil
  else
    error("serialize: can't save a " .. tv)
  end
end

-- Returns Lua source ("return { ... }") for a value made of tables,
-- strings, numbers and booleans.
function serialize.encode(v)
  local out = { "return " }
  encode_value(v, "", {}, out)
  out[#out + 1] = "\n"
  return table.concat(out)
end

-- Reads text made by encode. Returns the value, or nil and an error.
function serialize.decode(text)
  if type(text) ~= "string" then return nil, "nothing to read" end
  if text:byte(1) == 27 then return nil, "not a text file" end -- refuse compiled Lua
  local fn, err = loadstring(text, "=data")
  if not fn then return nil, err end
  setfenv(fn, { math = { huge = math.huge } })
  local ok, result = pcall(fn)
  if not ok then return nil, result end
  return result
end

return serialize
