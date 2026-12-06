-- The colours games can use by name: color = "coral", text("Hi", 4, 4, "sky").
-- Hex strings ("#ff8800") and {r, g, b} tables (0 to 1) work too.
local palette = {}

palette.order = {
  "black", "night", "navy", "plum", "brown", "gray", "silver", "white",
  "red", "coral", "orange", "yellow", "green", "mint", "teal", "blue",
  "sky", "purple", "lavender", "pink",
}

palette.hex = {
  black = "#1B1724", night = "#272238", navy = "#2E3A6B", plum = "#6B3E75",
  brown = "#8A5A44", gray = "#7F849C", silver = "#C6C9D8", white = "#FFF8F0",
  red = "#E8505B", coral = "#FF7A6B", orange = "#FF9F43", yellow = "#FFD166",
  green = "#4FBF6B", mint = "#8AE6A9", teal = "#2BB3B1", blue = "#3E8EDE",
  sky = "#86CDFF", purple = "#8E6CEF", lavender = "#BBA8FF", pink = "#FF8FC7",
}

local function from_hex(h)
  h = h:gsub("^#", "")
  if #h == 3 then h = h:gsub("(.)", "%1%1") end
  if not h:match("^%x%x%x%x%x%x$") and not h:match("^%x%x%x%x%x%x%x%x$") then return nil end
  local r, g, b = tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16)
  local a = #h == 8 and tonumber(h:sub(7, 8), 16) / 255 or 1
  return { r / 255, g / 255, b / 255, a }
end

palette.colors = {}
for name, h in pairs(palette.hex) do palette.colors[name] = from_hex(h) end

local cache = {}

-- Any colour a game might give → {r, g, b, a}, or nil if it isn't one.
function palette.resolve(c)
  if c == nil then return nil end
  if type(c) == "table" then
    return { tonumber(c[1]) or 1, tonumber(c[2]) or 1, tonumber(c[3]) or 1, tonumber(c[4]) or 1 }
  end
  if type(c) ~= "string" then return nil end
  local hit = palette.colors[c] or cache[c]
  if hit then return hit end
  if c:sub(1, 1) == "#" then
    hit = from_hex(c)
    if hit then cache[c] = hit end
    return hit
  end
  return nil
end

return palette
