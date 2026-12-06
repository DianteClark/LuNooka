-- Game tests: a game checking itself. A "Tests" file holds tests like:
--
--   test("catching fruit scores", function()
--     local basket = find("Basket")
--     spawn("Fruit", basket.x, basket.y - 30)
--     wait(1)
--     expect(game.score == 1, "catching a fruit should score")
--   end)
--
-- Each test gets a fresh game. wait(seconds) runs it (very fast, unseen);
-- hold("right") and let_go("right") press buttons; expect(...) checks.
local world = require("engine.world")
local sandbox = require("engine.sandbox")
local errors = require("engine.errors")
local Input = require("engine.input")

local checks = { NAME = "Tests", MAX_SECONDS = 30 }

local FAILED = "LUNOOKA_TEST_FAILED"

-- Runs every test. opts: sources (the game's code, without Tests), tests
-- (the Tests code), sprites, maps, sounds, start_map, width, height.
-- Returns { { name, ok, message, line, seconds } }, or nil and an explained error.
function checks.run(opts)
  local current -- the world the running test is using
  local list = {}
  local failure
  local env = setmetatable({}, { __index = function(_, k)
    if current then
      if k == "game" then return current.api.game end
      return current.api[k]
    end
  end })
  local function line_here(level)
    local info = debug.getinfo(level, "Sl")
    return info and info.currentline
  end
  function env.test(name, fn)
    if type(fn) ~= "function" then error("test() needs a name and a function, like test(\"jumping\", function() ... end)", 2) end
    list[#list + 1] = { name = tostring(name), fn = fn, line = line_here(3) }
  end
  function env.expect(ok, message)
    if not ok then
      failure = { message = message and tostring(message) or "this wasn't true", line = line_here(3) }
      error(FAILED, 0)
    end
  end
  function env.wait(seconds)
    coroutine.yield(math.max(1, math.floor((tonumber(seconds) or 0) * 60 + 0.5)))
  end
  local function key_for(button)
    local b = Input.BUTTONS[Input.ALIASES[button] or button]
    return b and b.keys[1] or tostring(button)
  end
  function env.hold(button) current.input:keypressed(key_for(button)) end
  function env.let_go(button) current.input:keyreleased(key_for(button)) end
  function env.tap(button)
    current.input:keypressed(key_for(button))
    coroutine.yield(1)
    current.input:keyreleased(key_for(button))
  end
  -- The tests can be written outside any test(), too: that part runs first.
  local fn, err = sandbox.compile(opts.tests or "", checks.NAME)
  if not fn then
    local obj, line, rest = tostring(err):match("^([%w_]+):(%d+): (.*)$")
    return nil, errors.explain({ message = rest or err, object = obj or checks.NAME, line = tonumber(line) }, {})
  end
  setfenv(fn, env)
  local names = { [checks.NAME] = true }
  for _, s in ipairs(opts.sources or {}) do names[s.name] = true end
  local ok, e = sandbox.call(names, fn)
  if not ok then return nil, errors.explain(e, {}) end

  local results = {}
  for _, t in ipairs(list) do
    failure = nil
    current = world.new({ sources = opts.sources, sprites = opts.sprites, maps = opts.maps, sounds = opts.sounds,
      start_map = opts.start_map, width = opts.width, height = opts.height, time_limit = 2 })
    current.muted = true
    local r = { name = t.name, ok = true, line = t.line, seconds = 0 }
    if current.error then
      r.ok, r.message, r.line, r.object = false, current.error.title .. ": " .. current.error.text, current.error.line, current.error.object
    else
      local co = coroutine.create(t.fn)
      local frames = 0
      while true do
        sandbox.begin(2)
        local okc, res = coroutine.resume(co)
        sandbox.finish()
        if not okc then
          if res == FAILED then
            r.ok, r.message, r.line = false, failure.message, failure.line
          else
            local msg = tostring(res)
            local obj, line, rest = msg:match("^([%w_]+):(%d+): (.*)$")
            local ex = errors.explain({ message = rest or msg, object = obj, line = tonumber(line) }, {})
            r.ok, r.message, r.line, r.object = false, ex.title .. ": " .. ex.text, ex.line, obj
          end
          break
        end
        if coroutine.status(co) == "dead" then break end
        -- Run the game for the frames asked.
        for _ = 1, tonumber(res) or 1 do
          current:step()
          frames = frames + 1
          if current.error then break end
        end
        if current.error then
          local ce = current.error
          r.ok, r.message, r.line, r.object = false, "The game stopped: " .. ce.title .. ". " .. (ce.text or ""), ce.line, ce.object
          break
        end
        if frames > checks.MAX_SECONDS * 60 then
          r.ok, r.message = false, "This test waited too long (over " .. checks.MAX_SECONDS .. " seconds of game)."
          break
        end
      end
      r.seconds = frames / 60
    end
    current:pause_music()
    results[#results + 1] = r
  end
  current = nil
  return results
end

-- A first Tests file, to show the way.
checks.STARTER = [[
-- Tests check that your game works, so changes don't break it.
-- Each test gets a fresh game. wait(seconds) lets it run;
-- hold("right") and let_go("right") press buttons; expect() checks.

test("the game starts", function()
  wait(0.5)
  expect(game ~= nil, "there should be a Game")
end)

test("things appear", function()
  wait(1)
  expect(count() > 0, "something should be in the game after a second")
end)
]]

return checks
