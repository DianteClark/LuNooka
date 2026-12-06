local world = require("engine.world")
local starter = require("core.starter")

-- make({ Game = "...", Ball = "..." }) → a world, with prints collected.
local function make(files, order, opts)
  local sources = {}
  order = order or {}
  local seen = {}
  for _, n in ipairs(order) do sources[#sources + 1] = { name = n, text = files[n] } seen[n] = true end
  local rest = {}
  for n in pairs(files) do if not seen[n] then rest[#rest + 1] = n end end
  table.sort(rest)
  for _, n in ipairs(rest) do sources[#sources + 1] = { name = n, text = files[n] } end
  local printed = {}
  opts = opts or {}
  local w = world.new({ sources = sources, on_print = function(t) printed[#printed + 1] = t end,
    time_limit = opts.time_limit })
  w.muted = true
  return w, printed
end

local function run(w, frames)
  for _ = 1, frames do w:step() end
end

local function no_error(w)
  check(not w.error, w.error and (w.error.title .. ": " .. w.error.text .. " [" .. tostring(w.error.raw) .. "]"))
end

return {
  starter_game_runs = function()
    local w = make(starter.files, starter.order)
    no_error(w)
    run(w, 120)
    no_error(w)
    equal(w.game.lives, 3)
    equal(w.api.count("Basket"), 1)
    check(w.api.count("Fruit") >= 1, "fruit is falling")
  end,

  events_and_own_values = function()
    local w = make({ Game = 'function create() spawn("Box", 10, 20) end',
      Box = 'w = 8\nfunction create() ready = true end\nfunction update(dt) n = (n or 0) + 1 end' })
    run(w, 3)
    no_error(w)
    local b = w.api.find("Box")
    equal(b.w, 8)
    equal(b.ready, true)
    equal(b.n, 3)
    equal(b.x, 10)
  end,

  things_land_on_solid_ground = function()
    local w = make({
      Game = 'function create() spawn("Ball", 50, 20) spawn("Floor", 50, 100) end',
      Ball = 'use("gravity")\nw = 10\nh = 10',
      Floor = 'solid = true\nw = 200\nh = 20',
    })
    run(w, 180)
    no_error(w)
    local b = w.api.find("Ball")
    equal(b.y, 100 - 10 - 5, "resting on top of the floor")
    check(b.on_floor, "knows it's on the floor")
    equal(b.vy, 0)
  end,

  hit_happens_once_per_touch = function()
    local w = make({
      Game = 'function create() spawn("A", 0, 0) spawn("B", 4, 0) end',
      A = 'hits = 0\nfunction hit(other) if other.is("B") then hits = hits + 1 end end',
      B = '',
    })
    run(w, 10)
    no_error(w)
    equal(w.api.find("A").hits, 1)
  end,

  spawn_destroy_find = function()
    local w = make({
      Game = 'function create() for i = 1, 3 do spawn("Coin", i * 20, 10) end end\n' ..
        'function update() if frame == 2 then find("Coin").destroy() end end',
      Coin = '',
    })
    equal(w.api.count("Coin"), 3)
    run(w, 3)
    no_error(w)
    equal(w.api.count("Coin"), 2)
  end,

  timers = function()
    local w = make({
      Game = 'ticks = 0\nfunction create() after(0.5, function() done = true end)\n' ..
        'every(0.25, function() ticks = ticks + 1 end)\nspawn("Bomb", 0, 0) end',
      Bomb = 'function create() after(0.1, function() destroy() end)\nevery(0.05, function() game.bomb_ticks = (game.bomb_ticks or 0) + 1 end) end',
    })
    run(w, 61)
    no_error(w)
    equal(w.game.done, true)
    equal(w.game.ticks, 4)
    check(w.game.bomb_ticks <= 2, "a thing's timers stop when it's destroyed")
  end,

  typos_are_explained = function()
    local w = make({ Game = 'score = 0\nfunction update()\n  scroe = scroe + 1\nend' })
    run(w, 1)
    check(w.error, "it stopped")
    equal(w.error.object, "Game")
    equal(w.error.line, 3)
    check(w.error.text:find("Did you mean `score`", 1, true), w.error.text)
    equal(w.error.code, "  scroe = scroe + 1")
  end,

  unreadable_code_gives_an_empty_world = function()
    local w = make({ Game = 'function create(', Coin = '' })
    check(w.error)
    equal(#w.things, 0)
    equal(w.api.count("Coin"), 0)
    w:step()
    check(w:reload({ { name = "Game", text = 'function create() spawn("Coin", 1, 1) end' }, { name = "Coin", text = "" } }))
    equal(w.error, nil, "fixing it starts the game")
    equal(w.api.count("Coin"), 1)
  end,

  missing_end_is_explained = function()
    local w = make({ Game = 'function create()\n  x = 1\n' })
    check(w.error)
    equal(w.error.title, "Missing an `end`")
    check(w.error.text:find("line 1"), w.error.text)
  end,

  wrong_names_get_suggestions = function()
    local w = make({ Game = 'function create() spawn("Bassket", 0, 0) end', Basket = '' })
    check(w.error)
    equal(w.error.object, "Game")
    equal(w.error.line, 1)
    check(w.error.text:find("Did you mean \"Basket\"", 1, true), w.error.text)
    local w2 = make({ Game = 'use("platformer", { jumpp = 10 })' })
    check(w2.error and w2.error.text:find("no option called jumpp", 1, true), w2.error and w2.error.text)
  end,

  endless_loops_are_stopped = function()
    local w = make({ Game = 'function update()\n  while true do end\nend' }, nil, { time_limit = 0.05 })
    run(w, 1)
    check(w.error, "it stopped")
    equal(w.error.title, "This took too long")
    equal(w.error.line, 2)
  end,

  game_code_cant_reach_outside = function()
    local w = make({ Game = 'found = { os ~= nil, io ~= nil, love ~= nil, require ~= nil, loadstring ~= nil, debug ~= nil }' })
    no_error(w)
    for i = 1, 6 do equal(w.game.found[i], false, "item " .. i) end
  end,

  live_changes_keep_values = function()
    local w = make({ Game = 'n = 0\nfunction update() n = n + 1 end' })
    run(w, 5)
    local ok = w:reload({ { name = "Game", text = 'n = 0\nfunction update() n = n + 10 end' } })
    check(ok)
    run(w, 1)
    no_error(w)
    equal(w.game.n, 15, "kept n, used the new update")
    local ok2, err = w:reload({ { name = "Game", text = 'function update( n = 1 end' } })
    equal(ok2, false)
    check(err and err.title, "a typing mistake is explained")
    run(w, 1)
    equal(w.game.n, 25, "still running the code that worked")
  end,

  live_changes_update_values_the_code_sets = function()
    local w = make({ Game = 'function create() spawn("Box", 0, 0) end',
      Box = 'color = "orange"\nsize = 10\nfunction update() if frame == 2 then size = 99 end end' })
    run(w, 3)
    w:reload({ { name = "Game", text = 'function create() spawn("Box", 0, 0) end' },
      { name = "Box", text = 'color = "mint"\nsize = 20\nlives = 3' } })
    local b = w.api.find("Box")
    equal(b.color, "mint", "the code changed it, so it changes")
    equal(b.size, 99, "the game changed it, so it stays")
    equal(b.lives, 3, "new values appear")
  end,

  buttons_and_move = function()
    local w = make({ Game = 'function create() spawn("P", 100, 50) end\nfunction update() if pressed("a") then presses = (presses or 0) + 1 end end',
      P = 'use("move", { speed = 60 })' })
    w.input:keypressed("right")
    w.input:keypressed("space")
    run(w, 30)
    no_error(w)
    local p = w.api.find("P")
    check(math.abs(p.x - 130) < 0.01, "moved right for half a second: " .. p.x)
    equal(w.game.presses, 1, "pressed only counts once")
  end,

  platformer_jumps = function()
    local w = make({
      Game = 'function create() spawn("Hero", 50, 70) spawn("Floor", 50, 100) end',
      Hero = 'use("platformer", { sound = false })\nh = 16',
      Floor = 'solid = true\nw = 200\nh = 20',
    })
    run(w, 30)
    local hero = w.api.find("Hero")
    check(hero.on_floor, "landed")
    local ground_y = hero.y
    w.input:keypressed("z")
    run(w, 10)
    check(hero.y < ground_y - 10, "jumped")
    w.input:keyreleased("z")
    run(w, 90)
    no_error(w)
    check(hero.on_floor, "came back down")
  end,

  restart_starts_over = function()
    local w = make({ Game = 'n = 0\nfunction update() n = n + 1 if n == 5 then restart() end end' })
    run(w, 5)
    equal(w.game.n, 0)
  end,

  suggestions = function()
    local errors = require("engine.errors")
    equal(errors.suggest("scroe", { "score", "scale", "screen" }), "score")
    equal(errors.suggest("xyz", { "score" }), nil)
  end,
}
