-- Ready-made abilities. In an object's code: use("platformer", { jump = 260 })
--
-- Each ability has:
--   about    one line for people
--   options  name → { default, about }
--   start(o, opts, w)        once, when used
--   before(o, opts, w, dt)   every frame, before the object's update()
--   after(o, opts, w, dt)    every frame, after things have moved
local abilities = {}

local function sign(x) return x > 0 and 1 or (x < 0 and -1 or 0) end

local function approach(v, target, step)
  if v < target then return math.min(v + step, target) end
  return math.max(v - step, target)
end

local function axis(w, neg, pos, player)
  if player == 0 then player = nil end
  return (w.input:down(pos, player) and 1 or 0) - (w.input:down(neg, player) and 1 or 0)
end

abilities.move = {
  about = "Moves with the arrow keys (or WASD, or a gamepad), seen from above.",
  options = {
    speed = { 90, "How fast, in pixels per second" },
    only = { "both", "\"x\" to move only left and right, \"y\" for only up and down" },
    smooth = { 0, "0 starts and stops at once; bigger numbers glide" },
    player = { 0, "Which player moves it, 1 to 4, for couch co-op (0 lets anyone)" },
  },
  before = function(o, opts, w, dt)
    local ax = opts.only == "y" and 0 or axis(w, "left", "right", opts.player)
    local ay = opts.only == "x" and 0 or axis(w, "up", "down", opts.player)
    if ax ~= 0 and ay ~= 0 then ax, ay = ax * 0.7071, ay * 0.7071 end
    local tx, ty = ax * opts.speed, ay * opts.speed
    if opts.smooth > 0 then
      local step = opts.speed * dt * (20 / opts.smooth)
      o.vx, o.vy = approach(o.vx, tx, step), approach(o.vy, ty, step)
    else
      o.vx, o.vy = tx, ty
    end
    if ax ~= 0 then o.flip = ax < 0 end
  end,
}

abilities.platformer = {
  about = "Runs and jumps, side on. Press A (Z or Space) to jump; hold it to jump higher.",
  options = {
    speed = { 90, "Running speed" },
    jump = { 230, "Jump power" },
    gravity = { 640, "How hard it falls" },
    max_fall = { 420, "The fastest it can fall" },
    grip = { 12, "How quickly it speeds up and slows down (bigger is snappier)" },
    air_jumps = { 0, "Extra jumps in mid-air (1 makes a double jump)" },
    sound = { "jump", "The sound when jumping, or false for none" },
    player = { 0, "Which player moves it, 1 to 4, for couch co-op (0 lets anyone)" },
  },
  start = function(o)
    o._coyote, o._jump_buffer, o._air_jumps_left = 0, 0, 0
  end,
  before = function(o, opts, w, dt)
    local pl = opts.player ~= 0 and opts.player or nil
    local dir = axis(w, "left", "right", opts.player)
    o.vx = approach(o.vx, dir * opts.speed, opts.speed * opts.grip * dt)
    if dir ~= 0 then o.flip = dir < 0 end
    -- Forgiving jumps: a moment after leaving a ledge (coyote time), and a
    -- press just before landing (buffering), both still count.
    o._coyote = o.on_floor and 0.1 or math.max(0, o._coyote - dt)
    if o.on_floor then o._air_jumps_left = opts.air_jumps end
    if w.input:pressed("a", pl) or w.input:pressed("up", pl) then o._jump_buffer = 0.12
    else o._jump_buffer = math.max(0, o._jump_buffer - dt) end
    if o._jump_buffer > 0 and (o._coyote > 0 or o._air_jumps_left > 0) then
      if o._coyote <= 0 then o._air_jumps_left = o._air_jumps_left - 1 end
      o.vy = -opts.jump
      o._coyote, o._jump_buffer = 0, 0
      o.jumping = true
      if opts.sound then w.api.play(opts.sound) end
    end
    -- Letting go early makes a smaller hop.
    if o.jumping and o.vy < 0 and not (w.input:down("a", pl) or w.input:down("up", pl)) then
      o.vy = o.vy * 0.5
      o.jumping = false
    end
    if o.vy >= 0 then o.jumping = false end
    -- On a ladder, up and down climb; in water, everything floats.
    local climb = axis(w, "up", "down", opts.player)
    if o.on_ladder and (climb ~= 0 or o._climbing) and not o.jumping then
      o._climbing = true
      o.vy = climb * opts.speed * 0.7
      if o.on_floor and climb > 0 then o._climbing = false end
      return
    end
    o._climbing = false
    local g = opts.gravity * (o.vy > 0 and 1.25 or 1)
    local max_fall = opts.max_fall
    if o.in_water then
      g, max_fall = g * 0.3, max_fall * 0.25
      if w.input:pressed("a", pl) or w.input:pressed("up", pl) then o.vy = -opts.jump * 0.55 end
    end
    o.vy = math.min(max_fall, o.vy + g * dt)
  end,
}

abilities.gravity = {
  about = "Falls down, faster and faster.",
  options = {
    strength = { 400, "How hard it pulls" },
    max_fall = { 400, "The fastest it can fall" },
  },
  before = function(o, opts, _, dt)
    o.vy = math.min(opts.max_fall, o.vy + opts.strength * dt)
  end,
}

abilities.bounce = {
  about = "Bounces off the edges of the screen and off solid things.",
  options = {
    edges = { true, "Bounce off the screen edges" },
    bounciness = { 1, "1 keeps all its speed; 0.5 loses half each bounce" },
  },
  after = function(o, opts, w)
    local b = opts.bounciness
    if o.hit_wall then o.vx = -o.vx * b end
    if o.hit_floor or o.hit_ceiling then o.vy = -o.vy * b end
    if opts.edges then
      local l, t = w.camera.x, w.camera.y
      local r, btm = l + w.width, t + w.height
      if o.x - o.w / 2 < l then o.x, o.vx = l + o.w / 2, math.abs(o.vx) * b end
      if o.x + o.w / 2 > r then o.x, o.vx = r - o.w / 2, -math.abs(o.vx) * b end
      if o.y - o.h / 2 < t then o.y, o.vy = t + o.h / 2, math.abs(o.vy) * b end
      if o.y + o.h / 2 > btm then o.y, o.vy = btm - o.h / 2, -math.abs(o.vy) * b end
    end
  end,
}

abilities.wrap = {
  about = "Going off one side of the screen brings it back on the other.",
  options = {},
  after = function(o, _, w)
    local l, t = w.camera.x, w.camera.y
    if o.x < l - o.w / 2 then o.x = o.x + w.width + o.w end
    if o.x > l + w.width + o.w / 2 then o.x = o.x - w.width - o.w end
    if o.y < t - o.h / 2 then o.y = o.y + w.height + o.h end
    if o.y > t + w.height + o.h / 2 then o.y = o.y - w.height - o.h end
  end,
}

abilities.stay_on_screen = {
  about = "Can't leave the screen.",
  options = {},
  after = function(o, _, w)
    local l, t = w.camera.x, w.camera.y
    local nx = math.max(l + o.w / 2, math.min(l + w.width - o.w / 2, o.x))
    local ny = math.max(t + o.h / 2, math.min(t + w.height - o.h / 2, o.y))
    if nx ~= o.x then o.vx = 0 end
    if ny ~= o.y then o.vy = 0 end
    o.x, o.y = nx, ny
  end,
}

abilities.follow = {
  about = "Moves towards another thing, like an enemy chasing the player.",
  options = {
    target = { "Player", "The name of the thing to follow" },
    speed = { 50, "How fast" },
    stop = { 0, "Stops when it's this close" },
  },
  before = function(o, opts, w)
    local t = w.api.find(opts.target)
    if not t then o.vx, o.vy = 0, 0 return end
    local dx, dy = t.x - o.x, t.y - o.y
    local d = math.sqrt(dx * dx + dy * dy)
    if d <= math.max(opts.stop, 0.5) then o.vx, o.vy = 0, 0 return end
    o.vx, o.vy = dx / d * opts.speed, dy / d * opts.speed
    if dx ~= 0 then o.flip = dx < 0 end
  end,
}

abilities.camera = {
  about = "The camera follows this thing around a bigger world.",
  options = {
    smooth = { 8, "How quickly the camera catches up (0 sticks exactly)" },
    world_width = { 0, "Keep the camera inside a world this wide (0: the map's size, or no limit)" },
    world_height = { 0, "Keep the camera inside a world this tall (0: the map's size, or no limit)" },
  },
  after = function(o, opts, w, dt)
    local tx, ty = o.x - w.width / 2, o.y - w.height / 2
    local ww, wh = opts.world_width, opts.world_height
    if w.map then
      if ww <= 0 then ww = w.map.w * w.map.tile end
      if wh <= 0 then wh = w.map.h * w.map.tile end
    end
    if ww > 0 then tx = math.max(0, math.min(math.max(0, ww - w.width), tx)) end
    if wh > 0 then ty = math.max(0, math.min(math.max(0, wh - w.height), ty)) end
    if opts.smooth <= 0 then
      w.camera.x, w.camera.y = tx, ty
    else
      local k = 1 - math.exp(-opts.smooth * dt)
      w.camera.x = w.camera.x + (tx - w.camera.x) * k
      w.camera.y = w.camera.y + (ty - w.camera.y) * k
    end
  end,
}

abilities.spin = {
  about = "Keeps turning round.",
  options = { speed = { 180, "Degrees per second (negative spins the other way)" } },
  before = function(o, opts, _, dt)
    o.angle = (o.angle + opts.speed * dt) % 360
  end,
}

abilities.bob = {
  about = "Floats gently up and down.",
  options = {
    height = { 3, "How far it moves, in pixels" },
    speed = { 2, "Bobs per second" },
  },
  start = function(o) o._bob_time = love.math and love.math.random() * 10 or 0 end,
  before = function(o, opts, _, dt)
    local before = math.sin(o._bob_time * opts.speed * math.pi * 2) * opts.height
    o._bob_time = o._bob_time + dt
    local now = math.sin(o._bob_time * opts.speed * math.pi * 2) * opts.height
    o.y = o.y + (now - before)
  end,
}

abilities.remove_offscreen = {
  about = "Removes itself once it's well off the screen (good for bullets and falling things).",
  options = { margin = { 32, "How far off the screen, in pixels" } },
  after = function(o, opts, w)
    local m = opts.margin
    local l, t = w.camera.x, w.camera.y
    if o.x < l - m or o.x > l + w.width + m or o.y < t - m or o.y > t + w.height + m then
      w.api.destroy_thing(o)
    end
  end,
}

abilities.ORDER = { "move", "platformer", "gravity", "bounce", "wrap", "stay_on_screen", "follow",
  "camera", "spin", "bob", "remove_offscreen" }

-- Fills in defaults and checks the options. Returns opts, or nil and a message.
function abilities.prepare(name, given)
  local a = abilities[name]
  if type(a) ~= "table" or not a.about then
    return nil, "there's no ability called \"" .. tostring(name) .. "\""
  end
  if given ~= nil and type(given) ~= "table" then
    return nil, "the options for \"" .. name .. "\" go in { }, like use(\"" .. name .. "\", { speed = 100 })"
  end
  local opts = {}
  for k, v in pairs(given or {}) do
    local spec = a.options[k]
    if not spec then
      local list = {}
      for o in pairs(a.options) do list[#list + 1] = o end
      table.sort(list)
      return nil, "\"" .. name .. "\" has no option called " .. tostring(k) ..
        (#list > 0 and (". It has: " .. table.concat(list, ", ")) or "")
    end
    if type(spec[1]) == "number" and type(v) ~= "number" then
      return nil, "the " .. k .. " option of \"" .. name .. "\" needs a number"
    end
    opts[k] = v
  end
  for k, spec in pairs(a.options) do
    if opts[k] == nil then opts[k] = spec[1] end
  end
  return opts
end

return abilities
