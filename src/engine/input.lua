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

-- Couch co-op: with a player number, a button only listens to that
-- player's keys and gamepad. Players 3 and 4 use gamepads 3 and 4.
input.PLAYERS = {
  { left = { "a" }, right = { "d" }, up = { "w" }, down = { "s" }, a = { "space", "c" }, b = { "v", "lshift" }, start = { "tab" } },
  { left = { "left" }, right = { "right" }, up = { "up" }, down = { "down" }, a = { ".", "kp0" }, b = { ",", "rshift" },
    start = { "return" } },
  {}, {},
}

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

local function held(self, name, player)
  local b = input.BUTTONS[name]
  if not b then return self.keys[name] == true end
  local keys = player and input.PLAYERS[player] and input.PLAYERS[player][name] or (not player and b.keys) or {}
  for _, k in ipairs(keys) do if self.keys[k] then return true end end
  if love.joystick then
    for i, js in ipairs(love.joystick.getJoysticks()) do
      if js:isGamepad() and (not player or i == player) then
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
  for key, a in pairs(self.asked) do
    if self.now[key] == nil then self.now[key] = held(self, a[1], a[2]) end
  end
  local m = self.mouse
  if mouse_x then m.x, m.y = mouse_x, mouse_y end
  m.pressed = self.mouse_held and not self.mouse_was
  m.released = not self.mouse_held and self.mouse_was
  m.down = self.mouse_held
  self.mouse_was = self.mouse_held
end

-- The name asked for, and the key it's kept under ("left" or "left#2").
local function name_of(self, n, player)
  n = tostring(n)
  n = input.ALIASES[n] or n
  player = tonumber(player)
  if player and (player < 1 or player > 4) then player = nil end
  local key = player and (n .. "#" .. player) or n
  if not self.asked[key] then self.asked[key] = { n, player } end
  return key
end

function input:down(n, player)
  local k = name_of(self, n, player)
  return self.now[k] == true
end

function input:pressed(n, player)
  local k = name_of(self, n, player)
  return self.now[k] == true and not self.before[k]
end

function input:released(n, player)
  local k = name_of(self, n, player)
  return not self.now[k] and self.before[k] == true
end

return input
