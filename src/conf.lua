-- LÖVE settings. The window is opened by app/window.lua once we know the
-- screen size, so it can start large but not cover the whole desktop.
local testing = false
for _, a in ipairs(arg or {}) do
  if a == "--test" then testing = true end
end

function love.conf(t)
  t.identity = "lunooka"
  t.version = "11.5"
  t.console = false
  t.window = false
  t.modules.joystick = not testing
  t.modules.audio = not testing
  t.modules.sound = not testing
  t.modules.physics = false
  t.modules.video = false
  if testing then
    t.modules.graphics = false
    t.modules.font = false
    t.modules.image = false
  end
end
