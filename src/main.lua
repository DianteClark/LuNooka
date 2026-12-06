-- LuNooka: a cozy, code-first 2D game maker built on LÖVE.
--
--   love src           start the editor
--   love src --test    run the tests and quit (no window)

local function has_flag(flag)
  for _, a in ipairs(arg or {}) do
    if a == flag then return true end
  end
  return false
end

if has_flag("--test") then
  function love.load()
    local failed = require("tests.run")()
    love.event.quit(failed > 0 and 1 or 0)
  end
  return
end

local app = require("app.app")

function love.load()
  app.load()
end

function love.update(dt) app.update(dt) end
function love.draw() app.draw() end
function love.keypressed(key, scancode, isrepeat) app.keypressed(key, scancode, isrepeat) end
function love.keyreleased(key) app.keyreleased(key) end
function love.textinput(text) app.textinput(text) end
function love.mousepressed(x, y, button, istouch, presses) app.mousepressed(x, y, button, presses) end
function love.mousereleased(x, y, button) app.mousereleased(x, y, button) end
function love.mousemoved(x, y, dx, dy) app.mousemoved(x, y, dx, dy) end
function love.wheelmoved(x, y) app.wheelmoved(x, y) end
function love.filedropped(file) app.filedropped(file) end
function love.resize(w, h) app.resize(w, h) end
function love.focus(f) app.focus(f) end
function love.quit() return app.quit() end
