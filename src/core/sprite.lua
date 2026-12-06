-- A sprite: one or more frames of pixels, the same size, plus what the
-- game needs to know (its hitbox, its animations, what kind of tile each
-- frame is). No drawing to the screen here.
--
-- On disk: art/<Name>.png holds every frame side by side, and
-- art/<Name>.lua holds the rest.
local Sprite = {}
Sprite.__index = Sprite

Sprite.MAX_SIZE = 256
Sprite.TILE_KINDS = { "solid", "oneway", "ladder", "water" }

local function new_frame(w, h)
  return love.image.newImageData(w, h)
end

function Sprite.new(w, h)
  w = math.max(1, math.min(Sprite.MAX_SIZE, math.floor(w or 16)))
  h = math.max(1, math.min(Sprite.MAX_SIZE, math.floor(h or 16)))
  return setmetatable({
    w = w, h = h,
    frames = { new_frame(w, h) },
    fps = 8,
    hitbox = { x = 0, y = 0, w = w, h = h },
    animations = {},
    tiles = {},
    undos = {}, redos = {},
    version = 0,
  }, Sprite)
end

-- From a strip of frames side by side, and the saved details.
function Sprite.from_strip(strip, meta)
  meta = type(meta) == "table" and meta or {}
  local h = strip:getHeight()
  local w = math.floor(tonumber(meta.w) or h)
  if w < 1 or w > strip:getWidth() then w = strip:getWidth() end
  local s = Sprite.new(w, h)
  s.frames = {}
  local count = math.max(1, math.floor(strip:getWidth() / w))
  for i = 1, count do
    local f = new_frame(w, h)
    f:paste(strip, 0, 0, (i - 1) * w, 0, w, h)
    s.frames[i] = f
  end
  s.fps = tonumber(meta.fps) or 8
  if type(meta.hitbox) == "table" then
    local hb = meta.hitbox
    s.hitbox = { x = tonumber(hb.x) or 0, y = tonumber(hb.y) or 0, w = tonumber(hb.w) or w, h = tonumber(hb.h) or h }
  end
  if type(meta.animations) == "table" then
    for _, a in ipairs(meta.animations) do
      if type(a) == "table" and type(a.name) == "string" then
        s.animations[#s.animations + 1] = { name = a.name, from = tonumber(a.from) or 1, to = tonumber(a.to) or 1 }
      end
    end
  end
  if type(meta.tiles) == "table" then
    for k, v in pairs(meta.tiles) do
      if tonumber(k) and type(v) == "string" then s.tiles[tonumber(k)] = v end
    end
  end
  return s
end

function Sprite:to_strip()
  local strip = love.image.newImageData(self.w * #self.frames, self.h)
  for i, f in ipairs(self.frames) do strip:paste(f, (i - 1) * self.w, 0, 0, 0, self.w, self.h) end
  return strip
end

function Sprite:meta()
  local anims = {}
  for i, a in ipairs(self.animations) do anims[i] = { name = a.name, from = a.from, to = a.to } end
  local tiles = {}
  for k, v in pairs(self.tiles) do tiles[k] = v end
  return { w = self.w, h = self.h, frames = #self.frames, fps = self.fps,
    hitbox = { x = self.hitbox.x, y = self.hitbox.y, w = self.hitbox.w, h = self.hitbox.h },
    animations = anims, tiles = tiles }
end

-- The frames of an animation by name (or all of them): from, to.
function Sprite:range(anim)
  for _, a in ipairs(self.animations) do
    if a.name == anim then
      local from = math.max(1, math.min(#self.frames, a.from))
      return from, math.max(from, math.min(#self.frames, a.to))
    end
  end
  return 1, #self.frames
end

-- ------------------------------------------------------------------ undo ---

-- Call before a change: remembers everything the change could touch.
function Sprite:remember(label)
  local frames = {}
  for i, f in ipairs(self.frames) do frames[i] = f:clone() end
  self.undos[#self.undos + 1] = { label = label, state = self:capture(frames) }
  if #self.undos > 100 then table.remove(self.undos, 1) end
  self.redos = {}
end

function Sprite:capture(frames)
  local m = self:meta()
  return { w = self.w, h = self.h, frames = frames, fps = self.fps, hitbox = m.hitbox, animations = m.animations, tiles = m.tiles }
end

local function restore(self, st)
  self.w, self.h, self.frames, self.fps = st.w, st.h, st.frames, st.fps
  self.hitbox = { x = st.hitbox.x, y = st.hitbox.y, w = st.hitbox.w, h = st.hitbox.h }
  self.animations = {}
  for i, a in ipairs(st.animations) do self.animations[i] = { name = a.name, from = a.from, to = a.to } end
  self.tiles = {}
  for k, v in pairs(st.tiles) do self.tiles[k] = v end
  self.version = self.version + 1
end

local function current(self)
  local frames = {}
  for i, f in ipairs(self.frames) do frames[i] = f:clone() end
  return self:capture(frames)
end

function Sprite:undo()
  local u = table.remove(self.undos)
  if not u then return nil end
  self.redos[#self.redos + 1] = { label = u.label, state = current(self) }
  restore(self, u.state)
  return u.label
end

function Sprite:redo()
  local r = table.remove(self.redos)
  if not r then return nil end
  self.undos[#self.undos + 1] = { label = r.label, state = current(self) }
  restore(self, r.state)
  return r.label
end

function Sprite:touch() self.version = self.version + 1 end

-- ---------------------------------------------------------------- pixels ---

function Sprite:inside(x, y) return x >= 0 and y >= 0 and x < self.w and y < self.h end

function Sprite:get(f, x, y)
  if not self:inside(x, y) then return 0, 0, 0, 0 end
  return self.frames[f]:getPixel(x, y)
end

-- Sets one pixel (with mirror = true, its reflection too).
function Sprite:set(f, x, y, c, mirror)
  local frame = self.frames[f]
  if not frame then return end
  if self:inside(x, y) then frame:setPixel(x, y, c[1], c[2], c[3], c[4] or 1) end
  if mirror then
    local mx = self.w - 1 - x
    if self:inside(mx, y) then frame:setPixel(mx, y, c[1], c[2], c[3], c[4] or 1) end
  end
end

-- Every pixel on a line from (x1, y1) to (x2, y2).
function Sprite.line_points(x1, y1, x2, y2)
  local pts = {}
  local dx, dy = math.abs(x2 - x1), -math.abs(y2 - y1)
  local sx, sy = x1 < x2 and 1 or -1, y1 < y2 and 1 or -1
  local err = dx + dy
  while true do
    pts[#pts + 1] = { x1, y1 }
    if x1 == x2 and y1 == y2 then break end
    local e2 = 2 * err
    if e2 >= dy then err = err + dy x1 = x1 + sx end
    if e2 <= dx then err = err + dx y1 = y1 + sy end
  end
  return pts
end

function Sprite:line(f, x1, y1, x2, y2, c, mirror)
  for _, p in ipairs(Sprite.line_points(x1, y1, x2, y2)) do self:set(f, p[1], p[2], c, mirror) end
end

function Sprite:rect(f, x1, y1, x2, y2, c, filled, mirror)
  if x1 > x2 then x1, x2 = x2, x1 end
  if y1 > y2 then y1, y2 = y2, y1 end
  for y = y1, y2 do
    for x = x1, x2 do
      if filled or x == x1 or x == x2 or y == y1 or y == y2 then self:set(f, x, y, c, mirror) end
    end
  end
end

-- An ellipse that fits inside the box from (x1, y1) to (x2, y2).
function Sprite:ellipse(f, x1, y1, x2, y2, c, filled, mirror)
  if x1 > x2 then x1, x2 = x2, x1 end
  if y1 > y2 then y1, y2 = y2, y1 end
  local cx, cy = (x1 + x2) / 2, (y1 + y2) / 2
  local rx, ry = (x2 - x1) / 2 + 0.5, (y2 - y1) / 2 + 0.5
  for y = y1, y2 do
    for x = x1, x2 do
      local dx, dy = (x - cx) / rx, (y - cy) / ry
      local d = dx * dx + dy * dy
      if d <= 1 then
        local edge = false
        if not filled then
          -- On the edge if a neighbour is outside.
          for _, n in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local ex, ey = (x + n[1] - cx) / rx, (y + n[2] - cy) / ry
            if ex * ex + ey * ey > 1 then edge = true end
          end
        end
        if filled or edge then self:set(f, x, y, c, mirror) end
      end
    end
  end
end

local function same(r1, g1, b1, a1, r2, g2, b2, a2)
  if a1 == 0 and a2 == 0 then return true end
  return math.abs(r1 - r2) < 0.002 and math.abs(g1 - g2) < 0.002 and math.abs(b1 - b2) < 0.002 and math.abs(a1 - a2) < 0.002
end

-- Fills the area of matching colour around (x, y).
function Sprite:fill(f, x, y, c)
  if not self:inside(x, y) then return 0 end
  local frame = self.frames[f]
  local r0, g0, b0, a0 = frame:getPixel(x, y)
  if same(r0, g0, b0, a0, c[1], c[2], c[3], c[4] or 1) then return 0 end
  local stack, n = { { x, y } }, 0
  local seen = {}
  while #stack > 0 do
    local p = table.remove(stack)
    local px, py = p[1], p[2]
    local key = py * self.w + px
    if self:inside(px, py) and not seen[key] then
      seen[key] = true
      local r, g, b, a = frame:getPixel(px, py)
      if same(r, g, b, a, r0, g0, b0, a0) then
        frame:setPixel(px, py, c[1], c[2], c[3], c[4] or 1)
        n = n + 1
        stack[#stack + 1] = { px + 1, py }
        stack[#stack + 1] = { px - 1, py }
        stack[#stack + 1] = { px, py + 1 }
        stack[#stack + 1] = { px, py - 1 }
      end
    end
  end
  return n
end

-- Moves every pixel of a frame by dx, dy (wrapping round the edges).
function Sprite:shift(f, dx, dy)
  local src = self.frames[f]:clone()
  local dst = self.frames[f]
  for y = 0, self.h - 1 do
    for x = 0, self.w - 1 do
      dst:setPixel((x + dx) % self.w, (y + dy) % self.h, src:getPixel(x, y))
    end
  end
end

function Sprite:flip(f, horizontal)
  local src = self.frames[f]:clone()
  local dst = self.frames[f]
  for y = 0, self.h - 1 do
    for x = 0, self.w - 1 do
      if horizontal then dst:setPixel(self.w - 1 - x, y, src:getPixel(x, y))
      else dst:setPixel(x, self.h - 1 - y, src:getPixel(x, y)) end
    end
  end
end

function Sprite:clear(f)
  local frame = self.frames[f]
  frame:mapPixel(function() return 0, 0, 0, 0 end)
end

-- ---------------------------------------------------------------- frames ---

function Sprite:add_frame(after, copy)
  local f = copy and self.frames[after]:clone() or new_frame(self.w, self.h)
  table.insert(self.frames, after + 1, f)
  for _, a in ipairs(self.animations) do
    if a.from > after then a.from = a.from + 1 end
    if a.to > after then a.to = a.to + 1 end
  end
  self:shift_tiles(after + 1, 1)
  return after + 1
end

function Sprite:delete_frame(i)
  if #self.frames <= 1 then return false end
  table.remove(self.frames, i)
  for _, a in ipairs(self.animations) do
    if a.from > i then a.from = a.from - 1 end
    if a.to >= i then a.to = math.max(a.from, a.to - 1) end
  end
  self.tiles[i] = nil
  self:shift_tiles(i + 1, -1)
  return true
end

function Sprite:move_frame(i, j)
  if j < 1 or j > #self.frames or i == j then return false end
  local f = table.remove(self.frames, i)
  table.insert(self.frames, j, f)
  local ti = self.tiles[i]
  self.tiles[i], self.tiles[j] = self.tiles[j], ti
  return true
end

-- Tile kinds belong to frames, so they move with them.
function Sprite:shift_tiles(from, by)
  local moved = {}
  for k, v in pairs(self.tiles) do
    if k >= from then moved[k + by] = v else moved[k] = v end
  end
  self.tiles = moved
end

-- Changes the size, keeping the pixels in the top-left (or centred).
function Sprite:resize(w, h, centre)
  w = math.max(1, math.min(Sprite.MAX_SIZE, math.floor(w)))
  h = math.max(1, math.min(Sprite.MAX_SIZE, math.floor(h)))
  local ox = centre and math.floor((w - self.w) / 2) or 0
  local oy = centre and math.floor((h - self.h) / 2) or 0
  for i, f in ipairs(self.frames) do
    local nf = new_frame(w, h)
    nf:paste(f, math.max(0, ox), math.max(0, oy), math.max(0, -ox), math.max(0, -oy), math.min(self.w, w), math.min(self.h, h))
    self.frames[i] = nf
  end
  local hb = self.hitbox
  if hb.x == 0 and hb.y == 0 and hb.w == self.w and hb.h == self.h then
    self.hitbox = { x = 0, y = 0, w = w, h = h }
  else
    hb.x, hb.y = hb.x + ox, hb.y + oy
  end
  self.w, self.h = w, h
end

return Sprite
