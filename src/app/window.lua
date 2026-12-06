-- The editor window: opens large but not covering the whole desktop,
-- remembers its size, place and fullscreen, and toggles fullscreen.
local settings = require("util.settings")

local window = {}

local MIN_W, MIN_H = 960, 600

function window.open()
  local dw, dh = love.window.getDesktopDimensions(1)
  local saved = settings.get("window")
  local w, h = math.floor(dw * 0.9), math.floor(dh * 0.88)
  if type(saved) == "table" and saved.w then w, h = saved.w, saved.h end
  w, h = math.max(MIN_W, math.min(w, dw)), math.max(MIN_H, math.min(h, dh))
  love.window.setMode(w, h, {
    resizable = true, minwidth = MIN_W, minheight = MIN_H, highdpi = true, vsync = 1,
    fullscreen = settings.get("fullscreen") == true, fullscreentype = "desktop",
  })
  if type(saved) == "table" and saved.x and not settings.get("fullscreen") then
    love.window.setPosition(saved.x, saved.y, saved.display or 1)
  end
  love.window.setTitle("LuNooka")
  local ok, icon = pcall(love.image.newImageData, "assets/icon.png")
  if ok then love.window.setIcon(icon) end
end

-- Remembers where the window is (not while fullscreen).
function window.remember()
  if love.window.getFullscreen() then return end
  local w, h = love.window.getMode()
  local x, y, display = love.window.getPosition()
  settings.set("window", { w = w, h = h, x = x, y = y, display = display })
end

function window.toggle_fullscreen()
  local on = not love.window.getFullscreen()
  if on then window.remember() end
  love.window.setFullscreen(on, "desktop")
  settings.set("fullscreen", on)
end

function window.is_fullscreen() return love.window.getFullscreen() end

return window
