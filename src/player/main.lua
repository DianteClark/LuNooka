-- A game made with LuNooka (https://github.com/DianteClark/LuNooka).
-- This little player runs it: the game itself is in the game/ folder.
--
--   Esc pauses   ·   F11 or Alt+Enter: fullscreen   ·   R restarts after a mistake
local world = require("engine.world")
local synth = require("engine.synth")
local serialize = require("util.serialize")

local fs = love.filesystem
local G = {}

local function files_in(dir, ext)
  local out = {}
  for _, f in ipairs(fs.getDirectoryItems(dir)) do
    local name = f:match("^(.+)%." .. ext .. "$")
    if name then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

local function load_game()
  local m = serialize.decode(fs.read("game/game.lua") or "") or {}
  G.meta = m
  local sources = {}
  local seen = {}
  for _, n in ipairs(m.objects or {}) do
    local t = n ~= "Tests" and fs.read("game/code/" .. n .. ".lua")
    if t then sources[#sources + 1] = { name = n, text = t } seen[n] = true end
  end
  for _, n in ipairs(files_in("game/code", "lua")) do
    if not seen[n] and n ~= "Tests" then sources[#sources + 1] = { name = n, text = fs.read("game/code/" .. n .. ".lua") } end
  end
  local sprites = {}
  for _, n in ipairs(files_in("game/art", "png")) do
    local ok, strip = pcall(love.image.newImageData, "game/art/" .. n .. ".png")
    local meta = serialize.decode(fs.read("game/art/" .. n .. ".lua") or "")
    if ok and meta then sprites[n] = { meta = meta, strip = strip } end
  end
  local maps = {}
  for _, n in ipairs(files_in("game/maps", "lua")) do
    local d = serialize.decode(fs.read("game/maps/" .. n .. ".lua") or "")
    if d then maps[n] = d end
  end
  local sounds = {}
  for _, n in ipairs(files_in("game/sounds", "lua")) do
    local d = serialize.decode(fs.read("game/sounds/" .. n .. ".lua") or "")
    if type(d) == "table" then
      if d.kind == "song" then sounds[n] = { kind = "song", song = synth.song(d.song) }
      else sounds[n] = { kind = "effect", params = synth.effect(d.params) } end
    end
  end
  G.world = world.new({ sources = sources, sprites = sprites, maps = maps, sounds = sounds,
    start_map = m.start_map, width = m.width or 320, height = m.height or 180 })
end

function love.load()
  love.keyboard.setKeyRepeat(false)
  load_game()
  local m = G.meta
  local w, h = m.width or 320, m.height or 180
  local dw, dh = love.window.getDesktopDimensions()
  local scale = math.max(1, math.floor(math.min(dw * 0.85 / w, dh * 0.85 / h)))
  love.window.setMode(w * scale, h * scale, { resizable = true, minwidth = w, minheight = h, vsync = 1, highdpi = false })
  love.window.setTitle(m.name or "A LuNooka game")
  if fs.getInfo("game/icon.png") then pcall(function() love.window.setIcon(love.image.newImageData("game/icon.png")) end) end
  G.canvas = love.graphics.newCanvas(w, h)
  G.canvas:setFilter("nearest", "nearest")
  G.acc = 0
end

local function view()
  local ww, wh = love.graphics.getDimensions()
  local w, h = G.canvas:getDimensions()
  local s = math.min(ww / w, wh / h)
  if s >= 1 then s = math.floor(s) end
  return math.floor((ww - w * s) / 2), math.floor((wh - h * s) / 2), s
end

function love.update(dt)
  local w = G.world
  local ox, oy, s = view()
  local mx, my = love.mouse.getPosition()
  w.mouse_x, w.mouse_y = (mx - ox) / s, (my - oy) / s
  w.input.mouse_held = love.mouse.isDown(1)
  if G.paused or w.error then return end
  G.acc = math.min(G.acc + dt, world.STEP * 5)
  while G.acc >= world.STEP do
    G.acc = G.acc - world.STEP
    w:step()
  end
end

local function say(lines)
  local w, h = G.canvas:getDimensions()
  local f = G.world:font()
  love.graphics.setFont(f)
  love.graphics.setColor(0, 0, 0, 0.72)
  love.graphics.rectangle("fill", 0, 0, w, h)
  local y = math.floor(h / 2 - #lines * 7)
  for i, l in ipairs(lines) do
    love.graphics.setColor(i == 1 and { 1, 0.82, 0.4 } or { 1, 1, 1 })
    love.graphics.printf(l, 8, y, w - 16, "center")
    y = y + (i == 1 and 16 or 12)
  end
end

function love.draw()
  local w = G.world
  love.graphics.setCanvas(G.canvas)
  w:draw()
  if w.error then
    local e = w.error
    say({ "Oops! " .. (e.title or "Something went wrong"), e.object and (e.object .. ", line " .. tostring(e.line)) or "",
      e.text or "", "", "Press R to start again" })
  elseif G.paused then
    say({ "Paused", "Esc to carry on", "Q to quit" })
  end
  love.graphics.setCanvas()
  love.graphics.clear(0, 0, 0, 1)
  local ox, oy, s = view()
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(G.canvas, ox, oy, 0, s, s)
end

function love.keypressed(key)
  if key == "f11" or (key == "return" and love.keyboard.isDown("lalt", "ralt")) then
    love.window.setFullscreen(not love.window.getFullscreen(), "desktop")
    return
  end
  if key == "escape" then G.paused = not G.paused G.world.input:release_all() return end
  if G.paused and key == "q" then love.event.quit() return end
  if G.world.error and key == "r" then G.world.error = nil G.world:start() return end
  G.world.input:keypressed(key)
end

function love.keyreleased(key) G.world.input:keyreleased(key) end

function love.focus(f)
  if not f then G.paused = true G.world.input:release_all() end
end
