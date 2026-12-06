-- Game feel: the little touches that make a game feel good.
--   tween(thing, { x = 100 }, 0.5, "bounce")   glide values over time
--   freeze(0.08)                               stop everything for a moment
--   flash(thing, "white", 0.1)                 light a thing up
--   squash(thing, 0.3)                         squish and stretch it
--   burst(x, y, "yellow", 12)                  a puff of particles
local feel = {}

-- Ways to glide from start (t = 0) to end (t = 1).
feel.EASES = {
  linear = function(t) return t end,
  smooth = function(t) return t * t * (3 - 2 * t) end,
  ["in"] = function(t) return t * t end,
  out = function(t) return 1 - (1 - t) * (1 - t) end,
  back = function(t) local s = 1.70158 return t * t * ((s + 1) * t - s) end,
  overshoot = function(t) local s = 1.70158 t = t - 1 return t * t * ((s + 1) * t + s) + 1 end,
  bounce = function(t)
    if t < 1 / 2.75 then return 7.5625 * t * t
    elseif t < 2 / 2.75 then t = t - 1.5 / 2.75 return 7.5625 * t * t + 0.75
    elseif t < 2.5 / 2.75 then t = t - 2.25 / 2.75 return 7.5625 * t * t + 0.9375
    else t = t - 2.625 / 2.75 return 7.5625 * t * t + 0.984375 end
  end,
  elastic = function(t)
    if t == 0 or t == 1 then return t end
    return 2 ^ (-10 * t) * math.sin((t - 0.075) * (2 * math.pi) / 0.3) + 1
  end,
}
feel.EASE_ORDER = { "smooth", "linear", "in", "out", "back", "overshoot", "bounce", "elastic" }

function feel.install(w, api, fail, suggest)
  w.tweens, w.particles, w.frozen = {}, {}, 0

  local function ease_fn(name)
    if name == nil then return feel.EASES.smooth end
    local f = feel.EASES[name]
    if not f then
      local s = suggest(tostring(name), feel.EASE_ORDER)
      fail("there's no ease called \"" .. tostring(name) .. "\"" .. (s and (". Did you mean \"" .. s .. "\"?") or
        (". Try one of: " .. table.concat(feel.EASE_ORDER, ", "))))
    end
    return f
  end

  function api.ease(name, t) return ease_fn(name)(math.max(0, math.min(1, tonumber(t) or 0))) end

  -- Glides values of a thing (or any table) to new ones over `seconds`.
  function api.tween(target, to, seconds, ease, done)
    if type(target) ~= "table" then fail("tween() needs a thing first, like tween(me, { y = 10 }, 0.5)") end
    if type(to) ~= "table" then fail("tween() needs the new values in { }, like tween(me, { y = 10 }, 0.5)") end
    if type(ease) == "function" then ease, done = nil, ease end
    local tw = { target = target, from = {}, to = {}, time = 0, seconds = math.max(0.001, tonumber(seconds) or 0.3),
      ease = ease_fn(ease), done = done }
    for k, v in pairs(to) do
      local start = target[k]
      if type(v) ~= "number" or type(start) ~= "number" then
        fail("tween() can only glide numbers, and " .. tostring(k) .. " isn't one")
      end
      tw.from[k], tw.to[k] = start, v
    end
    -- A new tween of the same value takes over from an older one.
    for _, other in ipairs(w.tweens) do
      if other.target == target then for k in pairs(to) do other.to[k], other.from[k] = nil, nil end end
    end
    w.tweens[#w.tweens + 1] = tw
    return tw
  end

  function api.freeze(seconds)
    w.frozen = math.max(w.frozen, math.min(1, tonumber(seconds) or 0.08))
  end

  function api.flash(target, color, seconds)
    if type(target) ~= "table" then fail("flash() needs a thing, like flash(me)") end
    target._flash = { color = color or "white", left = tonumber(seconds) or 0.1 }
  end

  -- Squishes a thing flat then lets it spring back (negative stretches it tall).
  function api.squash(target, amount, seconds)
    if type(target) ~= "table" then fail("squash() needs a thing, like squash(me)") end
    target._squash = { amount = math.max(-0.9, math.min(0.9, tonumber(amount) or 0.3)), time = 0,
      seconds = tonumber(seconds) or 0.25 }
  end

  -- A puff of particles. burst(x, y, "yellow", 12) or burst(x, y, { color, count, speed, size, life, gravity })
  function api.burst(x, y, color, count)
    local o = type(color) == "table" and color or { color = color, count = count }
    local n = math.max(1, math.min(200, math.floor(tonumber(o.count) or 10)))
    local speed, life = tonumber(o.speed) or 60, tonumber(o.life) or 0.5
    for _ = 1, n do
      local a = love.math.random() * math.pi * 2
      local s = speed * (0.4 + love.math.random() * 0.8)
      w.particles[#w.particles + 1] = { x = tonumber(x) or 0, y = tonumber(y) or 0, vx = math.cos(a) * s, vy = math.sin(a) * s,
        life = life * (0.6 + love.math.random() * 0.6), age = 0, size = tonumber(o.size) or 2,
        color = o.color or "white", gravity = tonumber(o.gravity) or 0 }
    end
    if #w.particles > 2000 then
      for _ = 1, #w.particles - 2000 do table.remove(w.particles, 1) end
    end
  end
end

-- Moves tweens, particles, flashes and squashes along. Returns true while
-- the game is frozen (so nothing else should move).
function feel.step(w, dt)
  -- Particles keep going, even when frozen.
  local keep = {}
  for _, p in ipairs(w.particles) do
    p.age = p.age + dt
    if p.age < p.life then
      p.vy = p.vy + p.gravity * dt
      p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
      keep[#keep + 1] = p
    end
  end
  w.particles = keep
  if w.frozen > 0 then
    w.frozen = math.max(0, w.frozen - dt)
    return true
  end
  local live, finished = {}, {}
  for _, tw in ipairs(w.tweens) do
    if tw.target._dead then
      -- The thing went: so does its tween.
    else
      tw.time = tw.time + dt
      local t = math.min(1, tw.time / tw.seconds)
      local k = tw.ease(t)
      for key, to in pairs(tw.to) do tw.target[key] = tw.from[key] + (to - tw.from[key]) * k end
      if t >= 1 then finished[#finished + 1] = tw else live[#live + 1] = tw end
    end
  end
  w.tweens = live
  for _, tw in ipairs(finished) do if tw.done then tw.done() end end
  for _, o in ipairs(w.things) do
    local f = rawget(o, "_flash")
    if f then
      f.left = f.left - dt
      if f.left <= 0 then o._flash = nil end
    end
    local sq = rawget(o, "_squash")
    if sq then
      sq.time = sq.time + dt
      if sq.time >= sq.seconds then o._squash = nil end
    end
  end
  return false
end

-- How much wider and taller a squashed thing is drawn.
function feel.squash_scale(o)
  local sq = rawget(o, "_squash")
  if not sq then return 1, 1 end
  local t = sq.time / sq.seconds
  local k = sq.amount * math.cos(t * math.pi * 2.5) * (1 - t)
  return 1 + k, 1 - k
end

return feel
