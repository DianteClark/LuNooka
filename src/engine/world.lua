-- A running game.
--
-- A game is a set of objects, each written as its own code file. Inside an
-- object's file, its own values are plain names: `x`, `vx`, `color`. The
-- file runs once for each copy ("thing") of the object, then these events
-- are called when they happen:
--
--   create()      once, just after it appears
--   update(dt)    every frame (dt is the time since the last one)
--   draw()        to draw it yourself (draw_self() draws the usual shape)
--   hit(other)    when it starts touching another thing
--   click()       when it's clicked
--
-- The "Game" object is special: there's always exactly one, it starts
-- first, and its draw() is for the score and other things that stay put on
-- the screen. Other objects reach its values through `game`.
local sandbox = require("engine.sandbox")
local errors = require("engine.errors")
local abilities = require("engine.abilities")
local palette = require("engine.palette")
local Input = require("engine.input")
local sfx = require("engine.sfx")
local Map = require("core.tilemap")
local feel = require("engine.feel")
local dialogue = require("engine.dialogue")

local world = {}
local World = {}
World.__index = World

world.STEP = 1 / 60
world.GAME = "Game"

-- The values every thing starts with, in the order the inspector shows them.
world.FIELDS = { "x", "y", "w", "h", "vx", "vy", "color", "shape", "sprite", "anim", "frame", "solid", "ghost",
  "visible", "layer", "angle", "scale", "alpha", "flip", "on_floor", "on_wall", "on_ceiling" }

local DEFAULT_COLORS = { "coral", "sky", "yellow", "mint", "lavender", "orange", "pink", "teal" }
world.DEFAULT_COLORS = DEFAULT_COLORS

-- ---------------------------------------------------------------- things ---

local methods = {}
local Thing = {}

Thing.__index = function(t, k)
  local m = methods[k]
  if not m then return nil end
  local bound = rawget(t, "_bound")
  local f = bound[k]
  if not f then
    f = function(...) return m(t, ...) end
    bound[k] = f
  end
  return f
end
Thing.__tostring = function(t) return t.name .. " #" .. t.id end

local function is_thing(v) return getmetatable(v) == Thing end
world.is_thing = is_thing

local function fail(msg) error(msg, 3) end

-- Each thing's code sees its own values first, then everything shared.
local function make_env(o, api)
  return setmetatable({}, {
    __index = function(_, k)
      local v = o[k]
      if v ~= nil then return v end
      if k == "me" then return o end
      return api[k]
    end,
    __newindex = function(_, k, v)
      local initial = rawget(o, "_initial")
      if type(v) ~= "function" and initial then
        if rawget(o, "_reloading") then
          -- New code is being swapped in. A value the code sets (like
          -- color = "mint") changes, unless the game has changed it since.
          local was = initial[k]
          initial[k] = v
          if rawget(o, k) ~= nil and not rawequal(o[k], was) then return end
        elseif rawget(o, "_starting") then
          initial[k] = v
        end
      end
      o[k] = v
    end,
  })
end

-- ----------------------------------------------------------------- world ---

-- opts: sources = { { name = "Game", text = "..." }, ... }, width, height,
--       on_print(text, object)
function world.new(opts)
  local w = setmetatable({
    width = opts.width or 320,
    height = opts.height or 180,
    on_print = opts.on_print,
    defs = {},
    order = {},
    names = {},
    input = Input.new(),
    time_limit = opts.time_limit or 1,
    draw_alpha = 1,
    sprites = {},
    env_owner = setmetatable({}, { __mode = "k" }),
  }, World)
  w.api = w:make_api()
  w:set_sprites(opts.sprites)
  w:set_maps(opts.maps, opts.start_map)
  w.sounds = opts.sounds or {}
  w:load(opts.sources or {})
  return w
end

-- The game's art: { Name = { meta = sprite meta, strip = ImageData } }.
-- Pictures are made for drawing only when there's a screen to draw on.
function World:set_sprites(list)
  self.sprites = {}
  for name, s in pairs(list or {}) do
    local e = { meta = s.meta }
    if love.graphics and s.strip then
      e.image = love.graphics.newImage(s.strip)
      e.image:setFilter("nearest", "nearest")
      e.quads = {}
      for i = 1, s.meta.frames or 1 do
        e.quads[i] = love.graphics.newQuad((i - 1) * s.meta.w, 0, s.meta.w, s.meta.h, e.image:getDimensions())
      end
    end
    self.sprites[name] = e
  end
end

-- The game's maps: { Name = map data }, and which one the game starts on.
function World:set_maps(list, start)
  self.maps = {}
  for name, d in pairs(list or {}) do self.maps[name] = d end
  self.start_map = start
  -- The map that's showing gets its new tiles straight away.
  if self.map_name and self.maps[self.map_name] then
    self.map = Map.from_data(self.maps[self.map_name])
  end
end

function World:map_names()
  local out = {}
  for k in pairs(self.maps or {}) do out[#out + 1] = k end
  table.sort(out)
  return out
end

-- Puts a map in place: everything but the Game goes (unless `keep`: the
-- first map keeps what the Game's create() made), and the objects placed
-- on the map appear.
function World:enter_map(name, keep)
  local d = self.maps[name]
  if not d then
    local s = errors.suggest(tostring(name), self:map_names())
    fail("there's no map called \"" .. tostring(name) .. "\"" .. (s and (". Did you mean \"" .. s .. "\"?") or
      ". Make one on the Map page"))
  end
  if not keep then
    for _, o in ipairs(self.things) do o._dead = true end
    for _, o in ipairs(self.spawned) do o._dead = true end
    self:flush()
  end
  self.map = Map.from_data(d)
  self.map_name = name
  self.camera.x, self.camera.y = 0, 0
  for _, p in ipairs(self.map.objects) do
    if self.defs[p.name] and p.name ~= world.GAME then self:spawn_thing(p.name, p.x, p.y) end
  end
  local entered = self.game and rawget(self.game, "entered")
  if type(entered) == "function" then entered(name) end
end

-- The frames an animation covers: from, to.
function World:anim_range(meta, anim)
  local n = meta.frames or 1
  if anim == "auto" or anim == nil then
    if meta.animations and meta.animations[1] then anim = meta.animations[1].name else return 1, n end
  end
  for _, a in ipairs(meta.animations or {}) do
    if a.name == anim then
      local from = math.max(1, math.min(n, a.from))
      return from, math.max(from, math.min(n, a.to))
    end
  end
  return nil
end

-- Compiles every object's code. Returns true, or false (and sets w.error).
function World:compile(sources)
  local defs, order, names = {}, {}, { [world.GAME] = true }
  for _, s in ipairs(sources) do names[s.name] = true end
  for i, s in ipairs(sources) do
    local fn, err = sandbox.compile(s.text, s.name)
    if not fn then
      local obj, line, rest = tostring(err):match("^([%w_]+):(%d+): (.*)$")
      return nil, { message = rest or err, object = obj or s.name, line = tonumber(line) }
    end
    defs[s.name] = { name = s.name, fn = fn, text = s.text,
      color = DEFAULT_COLORS[(i - 1) % #DEFAULT_COLORS + 1] }
    order[#order + 1] = s.name
  end
  if not defs[world.GAME] then
    defs[world.GAME] = { name = world.GAME, fn = function() end, text = "", color = "white" }
  end
  return { defs = defs, order = order, names = names }
end

function World:load(sources)
  self.error = nil
  local compiled, err = self:compile(sources)
  if not compiled then
    self.defs, self.order, self.names = {}, {}, { [world.GAME] = true }
    self.broken = true
    self:fail(err)
    self:start() -- an empty world, so everything that looks at it still works
    return false
  end
  self.broken = false
  self.defs, self.order, self.names = compiled.defs, compiled.order, compiled.names
  self:start()
  return true
end

-- Starts (or restarts) the game from the beginning.
function World:start()
  self.things, self.by_id, self.spawned = {}, {}, {}
  self.timers = {}
  self.next_id = 1
  self.time, self.frame = 0, 0
  self.camera = { x = 0, y = 0, shake = 0, shake_time = 0, ox = 0, oy = 0 }
  self.contacts = {}
  self.want_restart = false
  self.game = nil
  self.map, self.map_name, self.want_map = nil, nil, nil
  self.tweens, self.particles, self.frozen = {}, {}, 0
  dialogue.reset(self)
  if self.music_name then sfx.stop_music() end
  self.music_name = nil
  if self.broken then return end -- the code has a typing mistake: nothing can run
  self.error = nil
  self.input:release_all()
  self:guarded(function()
    self.game = self:spawn_thing(world.GAME, 0, 0)
    -- The first map starts by itself, unless the Game went somewhere already.
    if not self.want_map and self.start_map and self.maps[self.start_map] then
      self:enter_map(self.start_map, true)
    end
  end)
  self:flush()
  if self.want_map then self:change_map() end
end

-- Every call into game code goes through here.
function World:guarded(fn, ...)
  if self.error then return false end
  sandbox.begin(self.time_limit)
  local ok, err = sandbox.call(self.names, fn, ...)
  sandbox.finish()
  if not ok then self:fail(err) end
  return ok
end

-- Stops the game with an explained error.
function World:fail(err)
  local known = self:known_names()
  self.error = errors.explain(err, known)
  if self.error.object and self.defs[self.error.object] then
    local text = self.defs[self.error.object].text or ""
    local n = 0
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
      n = n + 1
      if n == self.error.line then self.error.code = line break end
    end
  end
end

-- Every name game code could mean, for "did you mean".
function World:known_names()
  local seen, list = {}, {}
  local function add(k) if type(k) == "string" and not seen[k] and k:sub(1, 1) ~= "_" then seen[k] = true list[#list + 1] = k end end
  for k in pairs(self.api) do add(k) end
  for k in pairs(methods) do add(k) end
  for _, f in ipairs(world.FIELDS) do add(f) end
  for k in pairs(self.defs or {}) do add(k) end
  for _, t in ipairs(self.things or {}) do for k in pairs(t) do add(k) end end
  if self.game then for k in pairs(self.game) do add(k) end end
  for _, ev in ipairs({ "create", "update", "draw", "hit", "click" }) do add(ev) end
  return list
end

-- Makes a new thing and runs its code. Errors go to the caller.
function World:spawn_thing(name, x, y, fields)
  local def = self.defs[name]
  if not def then
    local s = errors.suggest(tostring(name), self.order)
    fail("there's no object called \"" .. tostring(name) .. "\"" .. (s and (". Did you mean \"" .. s .. "\"?") or ""))
  end
  local id = self.next_id
  self.next_id = id + 1
  local o = setmetatable({
    name = name, id = id,
    x = tonumber(x) or 0, y = tonumber(y) or 0, w = 16, h = 16, vx = 0, vy = 0,
    color = def.color, shape = "box", solid = false, ghost = false, visible = true,
    layer = 0, angle = 0, scale = 1, alpha = 1, flip = false,
    anim = "auto", frame = 1, anim_speed = 1,
    on_floor = false, on_wall = false, on_ceiling = false,
    _bound = {}, _abilities = {}, _initial = {},
  }, Thing)
  rawset(o, "_world", self)
  if name == world.GAME then
    o.width, o.height = self.width, self.height
    o.background = "night"
    o.w, o.h, o.solid, o.ghost, o.visible = 0, 0, false, true, false
    self.game = o -- so `game.width` works inside the Game's own code
  end
  o._env = make_env(o, self.api)
  self.env_owner[o._env] = o
  self.by_id[id] = o
  if name ~= world.GAME then self.spawned[#self.spawned + 1] = o end
  setfenv(def.fn, o._env)
  rawset(o, "_starting", true)
  def.fn()
  rawset(o, "_starting", nil)
  if type(fields) == "table" then
    for k, v in pairs(fields) do o[k] = v end
  end
  -- A sprite gives the thing its size (its hitbox), unless the code set one.
  local spr = type(o.sprite) == "string" and self.sprites[o.sprite]
  if type(o.sprite) == "string" and not spr then
    local s = errors.suggest(o.sprite, self:sprite_names())
    fail("there's no sprite called \"" .. o.sprite .. "\"" .. (s and (". Did you mean \"" .. s .. "\"?") or
      ". Draw one on the Art page"))
  end
  if spr then
    local given = type(fields) == "table" and fields or {}
    local hb = spr.meta.hitbox or { w = spr.meta.w, h = spr.meta.h }
    if o._initial.w == nil and given.w == nil then o.w = hb.w end
    if o._initial.h == nil and given.h == nil then o.h = hb.h end
  end
  if type(rawget(o, "create")) == "function" then o.create() end
  return o
end

-- Adds new things to the world and takes away removed ones.
function World:flush()
  if #self.spawned > 0 then
    for _, o in ipairs(self.spawned) do
      if not o._dead then self.things[#self.things + 1] = o end
    end
    self.spawned = {}
  end
  local alive, removed = {}, false
  for _, o in ipairs(self.things) do
    if o._dead then
      removed = true
      self.by_id[o.id] = nil
    else
      alive[#alive + 1] = o
    end
  end
  if removed then self.things = alive end
end

-- ------------------------------------------------------------- stepping ---

local function call_event(o, ev, ...)
  local f = rawget(o, ev)
  if type(f) == "function" then f(...) end
end

local function overlaps(a, b)
  return math.abs(a.x - b.x) * 2 < a.w + b.w and math.abs(a.y - b.y) * 2 < a.h + b.h
end
world.overlaps = overlaps

-- Moves `o` by its speed, stopping at solid things.
-- The tiles a box covers on the map's colliding layers, as boxes:
-- { x, y (middle), w, h, kind, tile = true }. kinds: solid oneway ladder water
function World:tiles_in(x1, y1, x2, y2)
  local m = self.map
  if not m then return nil end
  local t = m.tile
  local out
  local cx1, cy1 = math.floor(x1 / t), math.floor(y1 / t)
  local cx2, cy2 = math.floor((x2 - 0.001) / t), math.floor((y2 - 0.001) / t)
  for li, layer in ipairs(m.layers) do
    if layer.collide then
      for cy = cy1, cy2 do
        for cx = cx1, cx2 do
          local kind = self:tile_kind(li, cx, cy)
          if kind then
            out = out or {}
            out[#out + 1] = { x = (cx + 0.5) * t, y = (cy + 0.5) * t, w = t, h = t, kind = kind, tile = true }
          end
        end
      end
    end
  end
  return out
end

-- What kind a map cell is (from its sprite frame), or nil.
function World:tile_kind(layer, cx, cy)
  local m = self.map
  local v = m:get(layer, cx, cy)
  if v == 0 then return nil end
  local sprite, frame = m:decode(v)
  local spr = sprite and self.sprites[sprite]
  return spr and spr.meta.tiles and spr.meta.tiles[frame] or nil
end

-- Moves `o` by its speed, stopping at solid things and solid tiles.
function World:move(o, dt, solids)
  o.hit_wall, o.hit_floor, o.hit_ceiling = false, false, false
  o.on_floor, o.on_wall, o.on_ceiling = false, false, false
  o.on_ladder, o.in_water = false, false
  local has_tiles = self.map ~= nil
  if o.solid or o.ghost or (#solids == 0 and not has_tiles) then
    o.x, o.y = o.x + o.vx * dt, o.y + o.vy * dt
    return
  end
  local prev_bottom = o.y + o.h / 2
  -- Everything in the way: solid things, solid tiles, and one-way tiles when
  -- coming down onto them from above.
  local function blockers(axis)
    local list
    for _, s in ipairs(solids) do
      if s ~= o and not s._dead and overlaps(o, s) then
        list = list or {}
        list[#list + 1] = s
      end
    end
    local tiles = has_tiles and self:tiles_in(o.x - o.w / 2, o.y - o.h / 2, o.x + o.w / 2, o.y + o.h / 2)
    for _, t in ipairs(tiles or {}) do
      if t.kind == "solid" or (t.kind == "oneway" and axis == "y" and o.vy > 0 and prev_bottom <= t.y - t.h / 2 + 0.01) then
        list = list or {}
        list[#list + 1] = t
      end
    end
    return list
  end
  o.x = o.x + o.vx * dt
  local hits = blockers("x")
  if hits then
    for _, s in ipairs(hits) do
      if o.vx > 0 or (o.vx == 0 and o.x < s.x) then o.x = math.min(o.x, s.x - (s.w + o.w) / 2)
      else o.x = math.max(o.x, s.x + (s.w + o.w) / 2) end
      if not s.tile then self:bump(o, s) end
    end
    o.hit_wall, o.on_wall = true, true
    o.vx = 0
  end
  o.y = o.y + o.vy * dt
  hits = blockers("y")
  if hits then
    for _, s in ipairs(hits) do
      if o.vy > 0 or (o.vy == 0 and o.y < s.y) then
        o.y = math.min(o.y, s.y - (s.h + o.h) / 2)
        o.hit_floor, o.on_floor = true, true
      else
        o.y = math.max(o.y, s.y + (s.h + o.h) / 2)
        o.hit_ceiling, o.on_ceiling = true, true
      end
      if not s.tile then self:bump(o, s) end
    end
    o.vy = 0
  end
  -- Standing still on something still counts as standing on it.
  if not o.on_floor then
    local bottom = o.y + o.h / 2
    for _, s in ipairs(solids) do
      if s ~= o and math.abs(o.x - s.x) * 2 < o.w + s.w and math.abs(bottom - (s.y - s.h / 2)) < 0.01 then
        o.on_floor = true
        self:bump(o, s)
        break
      end
    end
    if not o.on_floor and has_tiles then
      for _, t in ipairs(self:tiles_in(o.x - o.w / 2 + 0.01, bottom + 0.01, o.x + o.w / 2 - 0.01, bottom + 0.5) or {}) do
        if (t.kind == "solid" or t.kind == "oneway") and math.abs(bottom - (t.y - t.h / 2)) < 0.01 then
          o.on_floor = true
        end
      end
    end
  end
  -- Ladders and water just say what the thing is in.
  if has_tiles then
    for _, t in ipairs(self:tiles_in(o.x - o.w / 2, o.y - o.h / 2, o.x + o.w / 2, o.y + o.h / 2) or {}) do
      if t.kind == "ladder" then o.on_ladder = true end
      if t.kind == "water" then o.in_water = true end
    end
  end
end

local function pair_key(a, b)
  if a.id < b.id then return a.id .. ":" .. b.id end
  return b.id .. ":" .. a.id
end

function World:bump(a, b)
  self.touching_now[pair_key(a, b)] = { a, b }
end

-- One frame of the game.
function World:step(dt)
  if self.error then return end
  dt = dt or world.STEP
  sandbox.begin(self.time_limit)
  local ok, err = sandbox.call(self.names, self.run_frame, self, dt)
  sandbox.finish()
  if not ok then self:fail(err) end
  self:flush()
  if self.want_map and not self.error then self:change_map() end
  if self.want_restart and not self.error then self:start() end
end

-- Music that should be playing, playing again (after a pause, say).
function World:resume_music()
  local own = self.music_name and self.sounds[self.music_name]
  if own and own.kind == "song" and not self.muted then sfx.music(own.song) end
end

function World:pause_music()
  if self.music_name then sfx.stop_music() end
end

function World:change_map()
  local name = self.want_map
  self.want_map = nil
  self:guarded(function() self:enter_map(name) end)
  self:flush()
end

function World:run_frame(dt)
  self.input:update(self.mouse_x, self.mouse_y)
  self.touching_now = self.touching_now or {}
  -- While someone's talking, or the game is frozen for a moment, it waits.
  if dialogue.step(self, dt) then return end
  if feel.step(self, dt) then return end
  self.time = self.time + dt
  self.frame = self.frame + 1
  self.touching_now = {}

  -- Timers from after() and every().
  if #self.timers > 0 then
    local keep = {}
    local due = {}
    for _, t in ipairs(self.timers) do
      if not (t.owner and t.owner._dead) and not t.cancelled then
        t.left = t.left - dt
        if t.left <= 0 then
          due[#due + 1] = t
          if t.every then
            t.left = t.left + t.every
            keep[#keep + 1] = t
          end
        else
          keep[#keep + 1] = t
        end
      end
    end
    self.timers = keep
    for _, t in ipairs(due) do t.fn() end
  end

  call_event(self.game, "update", dt)
  self:animate(dt)
  for _, o in ipairs(self.things) do
    if not o._dead then
      for _, a in ipairs(o._abilities) do
        if a.def.before then a.def.before(o, a.opts, self, dt) end
      end
      if not o._dead then call_event(o, "update", dt) end
    end
  end

  local solids = {}
  for _, o in ipairs(self.things) do
    if o.solid and not o._dead then solids[#solids + 1] = o end
  end
  for _, o in ipairs(self.things) do
    if not o._dead then self:move(o, dt, solids) end
  end
  for _, o in ipairs(self.things) do
    if not o._dead then
      for _, a in ipairs(o._abilities) do
        if a.def.after then a.def.after(o, a.opts, self, dt) end
      end
    end
  end

  self:find_contacts()
  local before = self.contacts
  self.contacts = self.touching_now
  for key, pair in pairs(self.touching_now) do
    if not before[key] then
      local a, b = pair[1], pair[2]
      if not a._dead and not b._dead then call_event(a, "hit", b) end
      if not a._dead and not b._dead then call_event(b, "hit", a) end
    end
  end

  local m = self.input.mouse
  if m.pressed then
    local wx, wy = m.x + self.camera.x, m.y + self.camera.y
    for i = #self.things, 1, -1 do
      local o = self.things[i]
      if not o._dead and o.visible and rawget(o, "click")
        and math.abs(wx - o.x) * 2 <= o.w and math.abs(wy - o.y) * 2 <= o.h then
        o.click()
        break
      end
    end
  end

  local c = self.camera
  if c.shake_time > 0 then
    c.shake_time = math.max(0, c.shake_time - dt)
    local p = c.shake * (c.shake_time / math.max(0.001, c.shake_total))
    c.ox, c.oy = (love.math.random() * 2 - 1) * p, (love.math.random() * 2 - 1) * p
  else
    c.ox, c.oy = 0, 0
  end
end

function World:sprite_names()
  local out = {}
  for k in pairs(self.sprites) do out[#out + 1] = k end
  table.sort(out)
  return out
end

-- Moves sprite animations along.
function World:animate(dt)
  for _, o in ipairs(self.things) do
    local spr = o.sprite and self.sprites[o.sprite]
    if spr and o.anim then
      if o._anim ~= o.anim then o._anim, o._anim_t = o.anim, 0 end
      local from, to = self:anim_range(spr.meta, o.anim)
      if not from then
        local names = {}
        for _, a in ipairs(spr.meta.animations or {}) do names[#names + 1] = a.name end
        local s = errors.suggest(tostring(o.anim), names)
        fail(o.name .. "'s sprite " .. o.sprite .. " has no animation called \"" .. tostring(o.anim) .. "\"" ..
          (s and (". Did you mean \"" .. s .. "\"?") or (#names > 0 and (". It has: " .. table.concat(names, ", ")) or
          ". Add one on the Art page")))
      end
      o._anim_t = (o._anim_t or 0) + dt * (spr.meta.fps or 8) * (tonumber(o.anim_speed) or 1)
      o.frame = from + math.floor(o._anim_t) % (to - from + 1)
    end
  end
end

-- Finds every pair of things that overlap, using a grid so big games stay fast.
function World:find_contacts()
  local CELL = 32
  local grid = {}
  local floor = math.floor
  for _, o in ipairs(self.things) do
    if not o._dead and o.w > 0 and o.h > 0 then
      local x0, x1 = floor((o.x - o.w / 2) / CELL), floor((o.x + o.w / 2) / CELL)
      local y0, y1 = floor((o.y - o.h / 2) / CELL), floor((o.y + o.h / 2) / CELL)
      for gx = x0, x1 do
        for gy = y0, y1 do
          local key = gx * 100003 + gy
          local cell = grid[key]
          if not cell then cell = {} grid[key] = cell end
          cell[#cell + 1] = o
        end
      end
    end
  end
  local now = self.touching_now
  for _, cell in pairs(grid) do
    for i = 1, #cell - 1 do
      local a = cell[i]
      for j = i + 1, #cell do
        local b = cell[j]
        if overlaps(a, b) then now[pair_key(a, b)] = a.id < b.id and { a, b } or { b, a } end
      end
    end
  end
end

-- ---------------------------------------------------------------- rewind ---
-- A snapshot is the state of every thing's values, the timers and the
-- camera at one moment. Going back puts them all back. (Plain values go
-- back; `local` variables inside a thing's code don't.)

local function copy_values(t)
  local c = {}
  for k, v in pairs(t) do
    local tv = type(v)
    if tv ~= "function" and k ~= "_bound" and k ~= "_env" and k ~= "_world" then
      if tv == "table" and getmetatable(v) == nil and k:sub(1, 1) ~= "_" then
        -- Small lists of the thing's own (like an inventory) are copied too.
        local inner = {}
        for k2, v2 in pairs(v) do inner[k2] = v2 end
        c[k] = { __copy = inner }
      else
        c[k] = v
      end
    end
  end
  return c
end

local function put_back(t, c)
  for k, v in pairs(t) do
    if type(v) ~= "function" and c[k] == nil and k ~= "_bound" and k ~= "_env" and k ~= "_world" then t[k] = nil end
  end
  for k, v in pairs(c) do
    if type(v) == "table" and v.__copy then
      local inner = {}
      for k2, v2 in pairs(v.__copy) do inner[k2] = v2 end
      t[k] = inner
    else
      t[k] = v
    end
  end
end

function World:snapshot()
  local snap = { time = self.time, frame = self.frame, things = {}, timers = {}, map_name = self.map_name,
    camera = { x = self.camera.x, y = self.camera.y }, game = self.game and copy_values(self.game) }
  for i, o in ipairs(self.things) do
    if not o._dead then snap.things[#snap.things + 1] = { ref = o, values = copy_values(o) } end
  end
  for i, t in ipairs(self.timers) do snap.timers[i] = { ref = t, left = t.left, cancelled = t.cancelled } end
  return snap
end

function World:restore(snap)
  self.time, self.frame = snap.time, snap.frame
  self.camera.x, self.camera.y = snap.camera.x, snap.camera.y
  self.camera.shake_time = 0
  if self.game and snap.game then put_back(self.game, snap.game) end
  self.things, self.by_id, self.spawned = {}, {}, {}
  for _, e in ipairs(snap.things) do
    put_back(e.ref, e.values)
    e.ref._dead = nil
    self.things[#self.things + 1] = e.ref
    self.by_id[e.ref.id] = e.ref
  end
  self.timers = {}
  for _, t in ipairs(snap.timers) do
    t.ref.left, t.ref.cancelled = t.left, t.cancelled
    self.timers[#self.timers + 1] = t.ref
  end
  if snap.map_name ~= self.map_name and snap.map_name and self.maps[snap.map_name] then
    self.map = Map.from_data(self.maps[snap.map_name])
    self.map_name = snap.map_name
  end
  self.contacts, self.particles, self.tweens, self.frozen = {}, {}, {}, 0
  dialogue.reset(self)
  self.error = nil
end

-- ---------------------------------------------------------- live changes ---

-- Swaps in new code while the game keeps running: things keep their
-- values, and get the new functions and abilities. Returns true, or false
-- and an explained error (the game keeps the code that worked).
function World:reload(sources)
  local compiled, err = self:compile(sources)
  if not compiled then
    return false, errors.explain(err, self:known_names())
  end
  local was_error = self.error
  self.defs, self.order, self.names = compiled.defs, compiled.order, compiled.names
  if was_error or self.broken then
    self.broken = false
    -- It was stopped by a mistake: start again with the fixed code.
    self.error = nil
    self:start()
    return true
  end
  local all = { self.game }
  for _, o in ipairs(self.things) do all[#all + 1] = o end
  for _, o in ipairs(self.spawned) do all[#all + 1] = o end
  local ok = self:guarded(function()
    for _, o in ipairs(all) do
      local def = self.defs[o.name]
      if def then
        rawset(o, "_reloading", true)
        rawset(o, "_reused", {})
        setfenv(def.fn, o._env)
        local okc, e = pcall(def.fn)
        rawset(o, "_reloading", nil)
        if not okc then error(e, 0) end
        -- Abilities the code doesn't use any more go away.
        local keep = {}
        for _, a in ipairs(o._abilities) do
          if o._reused[a.name] then keep[#keep + 1] = a end
        end
        o._abilities = keep
        rawset(o, "_reused", nil)
      end
    end
  end)
  return ok, self.error
end

-- ---------------------------------------------------------------- methods ---
-- Called as plain names inside an object's code, or with a dot on another
-- thing: destroy(), other.destroy().

function methods.use(o, name, opts)
  if type(name) ~= "string" then fail("use() needs the name of an ability in quotes, like use(\"platformer\")") end
  local prepared, err = abilities.prepare(name, opts)
  if not prepared then fail(err) end
  local reused = rawget(o, "_reused")
  if reused then reused[name] = true end
  for _, a in ipairs(o._abilities) do
    if a.name == name then
      a.opts = prepared
      return
    end
  end
  local def = abilities[name]
  local entry = { name = name, def = def, opts = prepared }
  o._abilities[#o._abilities + 1] = entry
  if def.start then def.start(o, prepared, o._world) end
end

function methods.destroy(o)
  o._world.api.destroy_thing(o)
end

function methods.is(o, name) return o.name == name end

function methods.touching(o, name)
  for _, t in ipairs(o._world.things) do
    if t ~= o and not t._dead and (name == nil or t.name == name) and overlaps(o, t) then return t end
  end
  return nil
end

function methods.distance_to(o, other)
  if not is_thing(other) then fail("distance_to() needs another thing, like distance_to(find(\"Player\"))") end
  local dx, dy = other.x - o.x, other.y - o.y
  return math.sqrt(dx * dx + dy * dy)
end

-- In degrees: 0 is right, 90 is down.
function methods.angle_to(o, other)
  if not is_thing(other) then fail("angle_to() needs another thing") end
  return math.deg(math.atan2(other.y - o.y, other.x - o.x))
end

-- Sets its speed to head for (x, y).
function methods.move_toward(o, x, y, speed)
  local dx, dy = (tonumber(x) or o.x) - o.x, (tonumber(y) or o.y) - o.y
  local d = math.sqrt(dx * dx + dy * dy)
  if d < 0.5 then o.vx, o.vy = 0, 0 return end
  speed = tonumber(speed) or 60
  o.vx, o.vy = dx / d * speed, dy / d * speed
end

function methods.draw_self(o)
  o._world:draw_thing(o)
end

function methods.has(o, ability)
  for _, a in ipairs(o._abilities) do if a.name == ability then return true end end
  return false
end

world.methods = methods

-- -------------------------------------------------------------------- api ---

function World:make_api()
  local w = self
  local api = sandbox.builtins()
  local m = math

  -- Maths that games use all the time, without "math." in front.
  for _, k in ipairs({ "abs", "floor", "ceil", "min", "max", "sqrt", "sin", "cos", "atan2" }) do api[k] = m[k] end
  api.pi = m.pi
  function api.clamp(v, lo, hi) return m.max(lo, m.min(hi, v)) end
  function api.lerp(a, b, t) return a + (b - a) * t end
  function api.sign(v) return v > 0 and 1 or (v < 0 and -1 or 0) end
  function api.round(v) return m.floor(v + 0.5) end
  -- random() is 0 to 1; random(6) is 1 to 6; random(5, 10) is 5 to 10.
  function api.random(a, b)
    local r = love.math.random
    if a == nil then return r() end
    if b == nil then
      if a >= 1 and a == m.floor(a) then return r(1, a) end
      return r() * a
    end
    if a == m.floor(a) and b == m.floor(b) then return r(m.min(a, b), m.max(a, b)) end
    return a + r() * (b - a)
  end
  function api.pick(list)
    if type(list) ~= "table" or #list == 0 then fail("pick() needs a list, like pick({ \"red\", \"blue\" })") end
    return list[love.math.random(1, #list)]
  end

  function api.print(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    local info = debug.getinfo(2, "S")
    local from = info and info.source and info.source:sub(2)
    if w.on_print then w.on_print(table.concat(parts, "  "), from) end
  end

  -- Things.
  function api.spawn(name, x, y, fields)
    if type(name) ~= "string" then fail("spawn() needs an object name in quotes, like spawn(\"Coin\", 40, 20)") end
    if name == world.GAME then fail("there's only ever one Game, so it can't be spawned") end
    return w:spawn_thing(name, x, y, fields)
  end
  function api.find(name)
    for _, o in ipairs(w.things) do if not o._dead and o.name == name then return o end end
    for _, o in ipairs(w.spawned) do if not o._dead and o.name == name then return o end end
    return nil
  end
  function api.all(name)
    local out = {}
    for _, o in ipairs(w.things) do if not o._dead and (name == nil or o.name == name) then out[#out + 1] = o end end
    for _, o in ipairs(w.spawned) do if not o._dead and (name == nil or o.name == name) then out[#out + 1] = o end end
    return out
  end
  function api.count(name) return #api.all(name) end
  function api.destroy_thing(o)
    if not is_thing(o) then fail("that isn't a thing that can be destroyed") end
    if o.name == world.GAME then fail("the Game can't be destroyed. Try restart()") end
    o._dead = true
  end
  function api.restart() w.want_restart = true end
  -- Maps.
  function api.go_to(name)
    if type(name) ~= "string" then fail("go_to() needs a map name in quotes, like go_to(\"Cave\")") end
    if not w.maps[name] then
      local s = errors.suggest(name, w:map_names())
      fail("there's no map called \"" .. name .. "\"" .. (s and (". Did you mean \"" .. s .. "\"?") or
        ". Make one on the Map page"))
    end
    w.want_map = name
  end
  -- What kind of tile is at a point: "solid", "oneway", "ladder", "water" or nil.
  function api.tile_at(x, y)
    local m = w.map
    if not m then return nil end
    local cx, cy = math.floor((tonumber(x) or 0) / m.tile), math.floor((tonumber(y) or 0) / m.tile)
    for li = #m.layers, 1, -1 do
      local kind = w:tile_kind(li, cx, cy)
      if kind then return kind end
    end
    return nil
  end

  -- Time.
  local function add_timer(seconds, fn, every)
    seconds = tonumber(seconds)
    if not seconds then fail("this needs a number of seconds first, like after(2, function() ... end)") end
    if type(fn) ~= "function" then fail("this needs a function to run, like after(2, function() ... end)") end
    -- The timer belongs to whichever thing's code made it, and stops with it.
    local t = { left = seconds, fn = fn, every = every and m.max(seconds, 1 / 60) or nil,
      owner = w.env_owner[getfenv(fn)] }
    w.timers[#w.timers + 1] = t
    return t
  end
  function api.after(seconds, fn) return add_timer(seconds, fn, false) end
  function api.every(seconds, fn) return add_timer(seconds, fn, true) end
  function api.cancel(timer) if type(timer) == "table" then timer.cancelled = true end end

  -- Buttons and the mouse.
  api.mouse = w.input.mouse

  -- Sound and feel.
  local function sound_names(kind)
    local out = {}
    for k, v in pairs(w.sounds) do if v.kind == kind then out[#out + 1] = k end end
    if kind == "effect" then for _, k in ipairs(sfx.ORDER) do out[#out + 1] = k end end
    table.sort(out)
    return out
  end
  function api.play(name, volume, pitch)
    if type(name) ~= "string" then fail("play() needs a sound name in quotes, like play(\"coin\")") end
    local own = w.sounds[name]
    if not (own and own.kind == "effect") and not sfx.PRESETS[name] then
      if own and own.kind == "song" then fail("\"" .. name .. "\" is a song. Play it with music(\"" .. name .. "\")") end
      local s = errors.suggest(name, sound_names("effect"))
      fail("there's no sound called \"" .. name .. "\"" .. (s and (". Did you mean \"" .. s .. "\"?") or
        (". Try one of: " .. table.concat(sfx.ORDER, ", ") .. ", or make one on the Sound page")))
    end
    if w.muted then return end
    if own then sfx.play_params(own.params, volume, pitch) else sfx.play(name, volume, pitch) end
  end
  -- Music: a song from the Sound page, over and over.
  function api.music(name, volume)
    if type(name) ~= "string" then fail("music() needs a song name in quotes, like music(\"Theme\")") end
    local own = w.sounds[name]
    if not (own and own.kind == "song") then
      local s = errors.suggest(name, sound_names("song"))
      fail("there's no song called \"" .. name .. "\"" .. (s and (". Did you mean \"" .. s .. "\"?") or
        ". Make one on the Sound page"))
    end
    w.music_name = name
    if not w.muted then sfx.music(own.song, volume) end
  end
  function api.stop_music()
    w.music_name = nil
    sfx.stop_music()
  end
  function api.shake(power, seconds)
    local c = w.camera
    c.shake = tonumber(power) or 4
    c.shake_total = tonumber(seconds) or 0.3
    c.shake_time = c.shake_total
  end

  -- Drawing (inside draw() only).
  local lg = love.graphics
  local function drawing(what)
    if not w.drawing then fail(what .. "() only works inside draw()") end
  end
  local function color(c, fallback)
    local col = palette.resolve(c == nil and fallback or c)
    if not col then fail("\"" .. tostring(c) .. "\" isn't a colour LuNooka knows. Try \"coral\", \"sky\" or \"#ff8800\"") end
    lg.setColor(col[1], col[2], col[3], (col[4] or 1) * w.draw_alpha)
  end
  function api.rect(x, y, rw, rh, c, outline)
    drawing("rect")
    color(c, "white")
    if outline then lg.rectangle("line", x + 0.5, y + 0.5, rw - 1, rh - 1)
    else lg.rectangle("fill", x, y, rw, rh) end
  end
  function api.circle(x, y, r, c, outline)
    drawing("circle")
    color(c, "white")
    lg.circle(outline and "line" or "fill", x, y, r, m.max(12, m.floor(r * 3)))
  end
  function api.line(x1, y1, x2, y2, c)
    drawing("line")
    color(c, "white")
    lg.line(x1 + 0.5, y1 + 0.5, x2 + 0.5, y2 + 0.5)
  end
  -- text("Hi", 4, 4), text("Hi", 160, 90, "white", "center"), text("Big", 4, 4, "yellow", 2)
  function api.text(s, x, y, c, align, size)
    drawing("text")
    if type(align) == "number" then align, size = size, align end
    size = m.max(1, m.floor(tonumber(size) or 1))
    s = tostring(s)
    local font = w:font()
    lg.setFont(font)
    color(c, "white")
    local tw = font:getWidth(s) * size
    local ox = (align == "center" and tw / 2) or (align == "right" and tw) or 0
    lg.print(s, m.floor(x - ox), m.floor(y), 0, size, size)
  end

  feel.install(w, api, fail, errors.suggest)
  dialogue.install(w, api, fail)
  -- Buttons for a player: down("left", 2).
  function api.down(b, player) return w.input:down(b, player) end
  function api.pressed(b, player) return w.input:pressed(b, player) end
  function api.released(b, player) return w.input:released(b, player) end

  api.game = setmetatable({}, {
    __index = function(_, k) return w.game and w.game[k] end,
    __newindex = function(_, k, v) if w.game then w.game[k] = v end end,
  })
  api.camera = setmetatable({}, {
    __index = function(_, k) return w.camera[k] end,
    __newindex = function(_, k, v) w.camera[k] = v end,
  })
  setmetatable(api, { __index = function(_, k)
    if k == "time" then return w.time elseif k == "ticks" then return w.frame
    elseif k == "map" then
      local m = w.map
      return m and { name = w.map_name, width = m.w * m.tile, height = m.h * m.tile, tile = m.tile } or nil
    end
  end })
  return api
end

-- -------------------------------------------------------------- drawing ---

function World:font()
  if not world.pixel_font then
    world.pixel_font = love.graphics.newFont("assets/fonts/Silkscreen-Regular.ttf", 8, "mono")
    world.pixel_font:setFilter("nearest", "nearest")
  end
  return world.pixel_font
end

function World:draw_thing(o)
  local lg = love.graphics
  local spr = o.sprite and self.sprites[o.sprite]
  if spr and spr.image then
    -- The hitbox's middle sits on x, y; the picture is drawn around it.
    local m = spr.meta
    local hb = m.hitbox or { x = 0, y = 0, w = m.w, h = m.h }
    local f = math.max(1, math.min(#spr.quads, math.floor(tonumber(o.frame) or 1)))
    local tint = o.tint and palette.resolve(o.tint) or { 1, 1, 1 }
    lg.setColor(tint[1], tint[2], tint[3], self.draw_alpha)
    local qx, qy = feel.squash_scale(o)
    local sx = o.scale * (o.flip and -1 or 1) * qx
    local args = { spr.image, spr.quads[f], math.floor(o.x + 0.5), math.floor(o.y + hb.h / 2 * (1 - qy) + 0.5), math.rad(o.angle),
      sx, o.scale * qy, hb.x + hb.w / 2, hb.y + hb.h / 2 }
    lg.draw(unpack(args))
    local fl = rawget(o, "_flash")
    if fl then
      -- Light it up: the same picture again, added on top in the flash colour.
      local fc = palette.resolve(fl.color) or palette.colors.white
      lg.setBlendMode("add")
      lg.setColor(fc[1], fc[2], fc[3], self.draw_alpha)
      for _ = 1, 3 do lg.draw(unpack(args)) end
      lg.setBlendMode("alpha")
    end
    return
  end
  local fl = rawget(o, "_flash")
  local col = palette.resolve(fl and fl.color or o.color) or palette.colors.white
  lg.setColor(col[1], col[2], col[3], (col[4] or 1) * self.draw_alpha)
  local qx, qy = feel.squash_scale(o)
  local sw, sh = o.w * o.scale * qx, o.h * o.scale * qy
  lg.push()
  lg.translate(o.x, o.y)
  if o.angle ~= 0 then lg.rotate(math.rad(o.angle)) end
  if o.shape == "circle" then
    lg.circle("fill", 0, 0, math.min(sw, sh) / 2, math.max(16, math.floor(sw * 2)))
  else
    lg.rectangle("fill", -sw / 2, -sh / 2, sw, sh)
  end
  lg.pop()
end

-- Draws the game at 0,0, at its own size. The caller scales it up.
function World:draw()
  local lg = love.graphics
  local bg = palette.resolve(self.game and self.game.background) or palette.colors.night
  lg.clear(bg[1], bg[2], bg[3], 1)
  if not self.game then return end
  self.drawing = true
  sandbox.begin(self.time_limit)
  local ok, err = sandbox.call(self.names, function()
    local list = {}
    for i, o in ipairs(self.things) do
      if o.visible and not o._dead then list[#list + 1] = o end
      o._order = i
    end
    table.sort(list, function(a, b)
      if a.layer ~= b.layer then return a.layer < b.layer end
      return a._order < b._order
    end)
    local c = self.camera
    lg.push()
    lg.translate(-math.floor(c.x + c.ox + 0.5), -math.floor(c.y + c.oy + 0.5))
    self:draw_map(c)
    for _, o in ipairs(list) do
      self.draw_alpha = o.alpha
      if rawget(o, "draw") then o.draw() else self:draw_thing(o) end
    end
    -- Particles.
    for _, p in ipairs(self.particles) do
      local col = palette.resolve(p.color) or palette.colors.white
      lg.setColor(col[1], col[2], col[3], (col[4] or 1) * (1 - p.age / p.life))
      lg.rectangle("fill", math.floor(p.x - p.size / 2), math.floor(p.y - p.size / 2), p.size, p.size)
    end
    lg.pop()
    self.draw_alpha = 1
    call_event(self.game, "draw")
    dialogue.draw(self)
  end)
  sandbox.finish()
  self.drawing = false
  self.draw_alpha = 1
  lg.setColor(1, 1, 1, 1)
  if not ok and not self.error then self:fail(err) end
end

-- The map's tiles that can be seen, layer by layer.
function World:draw_map(c)
  local m = self.map
  if not m then return end
  local lg = love.graphics
  local t = m.tile
  local x1, y1 = math.max(0, math.floor(c.x / t) - 1), math.max(0, math.floor(c.y / t) - 1)
  local x2, y2 = math.min(m.w - 1, math.floor((c.x + self.width) / t) + 1), math.min(m.h - 1, math.floor((c.y + self.height) / t) + 1)
  lg.setColor(1, 1, 1, 1)
  for li = 1, #m.layers do
    local cells = m.layers[li].cells
    for cy = y1, y2 do
      for cx = x1, x2 do
        local v = cells[cy * m.w + cx]
        if v then
          local sprite, frame = m:decode(v)
          local spr = sprite and self.sprites[sprite]
          if spr and spr.image and spr.quads[frame] then lg.draw(spr.image, spr.quads[frame], cx * t, cy * t) end
        end
      end
    end
  end
end

-- The thing under a point in the game (for the inspector), topmost first.
function World:thing_at(x, y)
  local wx, wy = x + self.camera.x, y + self.camera.y
  local best
  for _, o in ipairs(self.things) do
    if o.visible and not o._dead and math.abs(wx - o.x) * 2 <= math.max(o.w, 4) and math.abs(wy - o.y) * 2 <= math.max(o.h, 4) then
      if not best or o.layer >= best.layer then best = o end
    end
  end
  return best
end

return world
