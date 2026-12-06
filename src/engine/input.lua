-- Game buttons. Games ask for buttons by name: down("left"), pressed("a").
-- Each button works from the keyboard and from any gamepad. Any other
-- key name works too: down("space"), pressed("r").
local input = {}
input.__index = input

input.BUTTONS = {
  left  = { keys = { "left", "a" }, pad = { "dpleft" }, axis = { "leftx", -1 } },
  right = { keys = { "right", "d" }, pad = { "dpright" }, axis = { "leftx", 1 } },
  up    = { keys = { "up", "w" }, pad = { "dpup" }, axis = { "lefty", -1 } },
  down  = { keys = { "down", "s" }, pad = { "dpdown" }, axis = { "lefty", 1 } },
  a     = { keys = { "z", "space", "j" }, pad = { "a" } },
  b     = { keys = { "x", "k", "lshift" }, pad = { "b", "x" } },
  start = { keys = { "return" }, pad = { "start" } },
}
input.ORDER = { "left", "right", "up", "down", "a", "b", "start" }

-- Extra names people reach for.
input.ALIASES = { jump = "a", fire = "b", shoot = "b", action = "a", enter = "start" }

function input.new()
  return setmetatable({
    keys = {},        -- keys held right now, from keypressed/keyreleased
    now = {},         -- name → held this frame
    before = {},      -- name → held last frame
    asked = {},       -- names the game has asked about
    mouse = { x = 0, y = 0, down = false, pressed = false, released = false },
    mouse_was = false,
    mouse_held = false,
  }, input)
end

function input:keypressed(key) self.keys[key] = true end
function input:keyreleased(key) self.keys[key] = nil end
function input:release_all()
  self.keys = {}
  self.mouse_held = false
end

local function held(self, name)
  local b = input.BUTTONS[name]
  if not b then return self.keys[name] == true end
  for _, k in ipairs(b.keys) do if self.keys[k] then return true end end
  if love.joystick then
    for _, js in ipairs(love.joystick.getJoysticks()) do
      if js:isGamepad() then
        for _, p in ipairs(b.pad) do if js:isGamepadDown(p) then return true end end
        if b.axis then
          local v = js:getGamepadAxis(b.axis[1])
          if v * b.axis[2] > 0.5 then return true end
        end
      end
    end
  end
  return false
end

-- Once per game frame.
function input:update(mouse_x, mouse_y)
  self.before, self.now = self.now, {}
  for _, name in ipairs(input.ORDER) do self.now[name] = held(self, name) end
  for name in pairs(self.asked) do
    if self.now[name] == nil then self.now[name] = held(self, name) end
  end
  local m = self.mouse
  if mouse_x then m.x, m.y = mouse_x, mouse_y end
  m.pressed = self.mouse_held and not self.mouse_was
  m.released = not self.mouse_held and self.mouse_was
  m.down = self.mouse_held
  self.mouse_was = self.mouse_held
end

local function name_of(n)
  n = tostring(n)
  return input.ALIASES[n] or n
end

function input:down(n)
  n = name_of(n)
  self.asked[n] = true
  return self.now[n] == true
end

function input:pressed(n)
  n = name_of(n)
  self.asked[n] = true
  return self.now[n] == true and not self.before[n]
end

function input:released(n)
  n = name_of(n)
  self.asked[n] = true
  return not self.now[n] and self.before[n] == true
end

return input
