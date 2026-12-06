-- A map: a grid of tiles in layers, and the objects placed on it. No
-- drawing here. Saved as maps/<Name>.lua.
--
-- A tile is a frame of a sprite, kept as "Sprite:frame" in a list of the
-- sprites used (`sets`) so each cell is just a number:
--   cell = set index * 1024 + frame   (0 is empty)
local Map = {}
Map.__index = Map

Map.MAX = 400
Map.LAYERS = { { name = "Behind", collide = false }, { name = "Ground", collide = true } }

function Map.new(w, h, tile)
  local m = setmetatable({
    w = math.max(1, math.min(Map.MAX, math.floor(w or 40))),
    h = math.max(1, math.min(Map.MAX, math.floor(h or 12))),
    tile = math.max(4, math.min(64, math.floor(tile or 16))),
    sets = {},
    layers = {},
    objects = {},
    undos = {}, redos = {},
    version = 0,
  }, Map)
  for i, l in ipairs(Map.LAYERS) do m.layers[i] = { name = l.name, collide = l.collide, cells = {} } end
  return m
end

function Map.from_data(d)
  if type(d) ~= "table" then return Map.new() end
  local m = Map.new(d.w, d.h, d.tile)
  if type(d.sets) == "table" then
    for i, s in ipairs(d.sets) do if type(s) == "string" then m.sets[i] = s end end
  end
  if type(d.layers) == "table" then
    for i, l in ipairs(d.layers) do
      if type(l) == "table" and m.layers[i] then
        for k, v in pairs(type(l.cells) == "table" and l.cells or {}) do
          k, v = tonumber(k), tonumber(v)
          if k and v and v > 0 then m.layers[i].cells[k] = v end
        end
      end
    end
  end
  if type(d.objects) == "table" then
    for _, o in ipairs(d.objects) do
      if type(o) == "table" and type(o.name) == "string" then
        m.objects[#m.objects + 1] = { name = o.name, x = tonumber(o.x) or 0, y = tonumber(o.y) or 0 }
      end
    end
  end
  return m
end

function Map:data()
  local layers = {}
  for i, l in ipairs(self.layers) do
    local cells = {}
    for k, v in pairs(l.cells) do cells[k] = v end
    layers[i] = { name = l.name, cells = cells }
  end
  local objects = {}
  for i, o in ipairs(self.objects) do objects[i] = { name = o.name, x = o.x, y = o.y } end
  local sets = {}
  for i, s in ipairs(self.sets) do sets[i] = s end
  return { w = self.w, h = self.h, tile = self.tile, sets = sets, layers = layers, objects = objects }
end

-- ------------------------------------------------------------------ tiles ---

-- "Grass", 3 → the number kept in a cell.
function Map:code(sprite, frame)
  for i, s in ipairs(self.sets) do
    if s == sprite then return i * 1024 + frame end
  end
  self.sets[#self.sets + 1] = sprite
  return #self.sets * 1024 + frame
end

-- The number in a cell → sprite name, frame (or nil).
function Map:decode(v)
  if not v or v <= 0 then return nil end
  local set = math.floor(v / 1024)
  return self.sets[set], v % 1024
end

function Map:inside(x, y) return x >= 0 and y >= 0 and x < self.w and y < self.h end

function Map:index(x, y) return y * self.w + x end

function Map:get(layer, x, y)
  if not self:inside(x, y) then return 0 end
  return self.layers[layer].cells[self:index(x, y)] or 0
end

function Map:set(layer, x, y, v)
  if not self:inside(x, y) then return false end
  local cells = self.layers[layer].cells
  local i = self:index(x, y)
  v = (v and v > 0) and v or nil
  if cells[i] == v then return false end
  cells[i] = v
  self.version = self.version + 1
  return true
end

function Map:rect(layer, x1, y1, x2, y2, v)
  if x1 > x2 then x1, x2 = x2, x1 end
  if y1 > y2 then y1, y2 = y2, y1 end
  local n = 0
  for y = y1, y2 do for x = x1, x2 do if self:set(layer, x, y, v) then n = n + 1 end end end
  return n
end

-- Fills the area of the same tile around (x, y).
function Map:fill(layer, x, y, v)
  if not self:inside(x, y) then return 0 end
  local from = self:get(layer, x, y)
  if from == (v or 0) then return 0 end
  local stack, n, seen = { { x, y } }, 0, {}
  while #stack > 0 do
    local p = table.remove(stack)
    local px, py = p[1], p[2]
    local k = self:index(px, py)
    if self:inside(px, py) and not seen[k] and self:get(layer, px, py) == from then
      seen[k] = true
      self:set(layer, px, py, v)
      n = n + 1
      stack[#stack + 1] = { px + 1, py }
      stack[#stack + 1] = { px - 1, py }
      stack[#stack + 1] = { px, py + 1 }
      stack[#stack + 1] = { px, py - 1 }
    end
  end
  return n
end

-- Changes the size in tiles, keeping what fits.
function Map:resize(w, h)
  w = math.max(1, math.min(Map.MAX, math.floor(w)))
  h = math.max(1, math.min(Map.MAX, math.floor(h)))
  for _, l in ipairs(self.layers) do
    local cells = {}
    for k, v in pairs(l.cells) do
      local x, y = k % self.w, math.floor(k / self.w)
      if x < w and y < h then cells[y * w + x] = v end
    end
    l.cells = cells
  end
  self.w, self.h = w, h
  self.version = self.version + 1
end

-- ----------------------------------------------------------------- objects ---

function Map:add_object(name, x, y)
  self.objects[#self.objects + 1] = { name = name, x = x, y = y }
  self.version = self.version + 1
  return #self.objects
end

-- The object placed nearest (x, y), within `reach` pixels.
function Map:object_at(x, y, reach)
  local best, best_d
  for i = #self.objects, 1, -1 do
    local o = self.objects[i]
    local d = math.max(math.abs(o.x - x), math.abs(o.y - y))
    if d <= (reach or 8) and (not best_d or d < best_d) then best, best_d = i, d end
  end
  return best
end

function Map:remove_object(i)
  table.remove(self.objects, i)
  self.version = self.version + 1
end

-- Objects whose name changed in the code.
function Map:rename_objects(old, new)
  local n = 0
  for _, o in ipairs(self.objects) do if o.name == old then o.name = new n = n + 1 end end
  return n
end

-- ------------------------------------------------------------------- undo ---

function Map:remember(label)
  self.undos[#self.undos + 1] = { label = label, data = self:data() }
  if #self.undos > 100 then table.remove(self.undos, 1) end
  self.redos = {}
end

local function restore(self, d)
  local m = Map.from_data(d)
  self.w, self.h, self.tile, self.sets, self.layers, self.objects = m.w, m.h, m.tile, m.sets, m.layers, m.objects
  self.version = self.version + 1
end

function Map:undo()
  local u = table.remove(self.undos)
  if not u then return nil end
  self.redos[#self.redos + 1] = { label = u.label, data = self:data() }
  restore(self, u.data)
  return u.label
end

function Map:redo()
  local r = table.remove(self.redos)
  if not r then return nil end
  self.undos[#self.undos + 1] = { label = r.label, data = self:data() }
  restore(self, r.data)
  return r.label
end

return Map
