local world = require("engine.world")
local feel = require("engine.feel")

local function make(code)
  local sources = {}
  for name, text in pairs(code) do sources[#sources + 1] = { name = name, text = text } end
  local w = world.new({ sources = sources })
  w.muted = true
  return w
end
local function run(w, n) for _ = 1, n do w:step() end end

return {
  tweens_glide_and_finish = function()
    local w = make({ Game = 'function create() spawn("Box", 0, 0) end',
      Box = 'function create() tween(me, { x = 100 }, 0.5, "out", function() arrived = true end) end' })
    run(w, 15)
    local b = w.api.find("Box")
    check(b.x > 50 and b.x < 100, "part way: " .. b.x)
    run(w, 30)
    equal(b.x, 100)
    equal(b.arrived, true)
    equal(math.floor(feel.EASES.bounce(1) * 1000 + 0.5), 1000)
    equal(feel.EASES.smooth(0.5), 0.5)
  end,

  freeze_stops_things_for_a_moment = function()
    local w = make({ Game = 'function create() spawn("Box", 0, 0) end', Box = 'vx = 60' })
    run(w, 1)
    local x = w.api.find("Box").x
    w.api.freeze(0.2)
    run(w, 6)
    equal(w.api.find("Box").x, x, "frozen")
    run(w, 10)
    check(w.api.find("Box").x > x, "moving again")
  end,

  bursts_fade_away = function()
    local w = make({ Game = 'function create() burst(50, 50, "yellow", 20) end' })
    equal(#w.particles, 20)
    run(w, 60)
    equal(#w.particles, 0)
    local w2 = make({ Game = 'function create() tween(game, { score = 1 }, 1, "bouncy") end' })
    check(w2.error and w2.error.text:find("Did you mean \"bounce\"", 1, true), w2.error and w2.error.text)
  end,

  each_player_has_their_own_keys = function()
    local w = make({ Game = 'function create() spawn("P1", 100, 50) spawn("P2", 100, 50) end',
      P1 = 'use("move", { player = 1 })', P2 = 'use("move", { player = 2 })' })
    w.input:keypressed("d")     -- player 1's right
    w.input:keypressed("left")  -- player 2's left
    run(w, 30)
    check(w.api.find("P1").x > 100, "player 1 went right")
    check(w.api.find("P2").x < 100, "player 2 went left")
    w.input:release_all()
    w.input:keypressed("left")
    run(w, 1)
    equal(w.api.down("left"), true, "without a number, any player's keys count")
    equal(w.api.down("left", 1), false)
  end,

  talking_waits_for_the_player = function()
    local w = make({ Game = [[
      n = 0
      function create()
        talk("Cat: Hello!\nYou: Hi.", function() done = true end)
        spawn("Box", 0, 0)
      end
      function update() n = n + 1 end
    ]], Box = 'vx = 60' })
    run(w, 5)
    equal(w.game.n, 0, "the game waits while someone talks")
    equal(w.dialog.current.who, "Cat")
    local function press()
      w.input:keypressed("z") w:step() w.input:keyreleased("z") w:step()
    end
    run(w, 30)
    press() -- next line
    equal(w.dialog.current.who, "You")
    run(w, 30)
    press()
    equal(w.game.done, true)
    run(w, 2)
    check(w.game.n > 0, "and carries on after")
  end,

  asking_gives_the_choice = function()
    local w = make({ Game = 'function create() ask("Fish?", { "Yes", "No" }, function(i, text) picked = text end) end' })
    run(w, 30)
    w.input:keypressed("down") w:step() w.input:keyreleased("down") w:step()
    w.input:keypressed("z") w:step() w.input:keyreleased("z") w:step()
    equal(w.game.picked, "No")
  end,

  rewinding_puts_things_back = function()
    local w = make({ Game = 'score = 0\nfunction create() spawn("Ball", 0, 0) every(0.5, function() score = score + 1 end) end',
      Ball = 'vx = 60\nbag = { "key" }\nfunction update() if ticks == 30 then destroy() spawn("Ball", 200, 0) end end' })
    run(w, 10)
    local snap = w:snapshot()
    local x = w.api.find("Ball").x
    run(w, 60)
    check(w.game.score >= 2)
    check(w.api.find("Ball").x ~= x, "a new ball")
    w.api.find("Ball").bag[2] = "map"
    w:restore(snap)
    equal(w.api.count("Ball"), 1)
    equal(w.api.find("Ball").x, x, "the first ball is back where it was")
    equal(#w.api.find("Ball").bag, 1, "its list is as it was")
    equal(w.game.score, 0)
    run(w, 31)
    equal(w.game.score, 1, "timers pick up where they were")
  end,

  game_tests_pass_and_fail = function()
    local checks = require("engine.checks")
    local starter = require("core.starter")
    local sources = {}
    for _, n in ipairs(starter.order) do sources[#sources + 1] = { name = n, text = starter.files[n] } end
    local results = assert(checks.run({ sources = sources, tests = [[
      test("the basket starts in the middle", function()
        expect(find("Basket").x == game.width / 2)
      end)
      test("holding right moves the basket", function()
        hold("right") wait(0.5) let_go("right")
        expect(find("Basket").x > game.width / 2)
      end)
      test("a fruit in the basket scores", function()
        local b = find("Basket")
        spawn("Fruit", b.x, b.y - 20)
        wait(1)
        expect(game.score >= 1, "it should score")
      end)
      test("this one fails on purpose", function()
        wait(0.1)
        expect(game.lives == 99, "lives should be 99")
      end)
      test("a typo is explained", function()
        expect(game.scroe == 0)
      end)
    ]] }))
    equal(#results, 5)
    check(results[1].ok, results[1].message)
    check(results[2].ok, results[2].message)
    check(results[3].ok, results[3].message)
    equal(results[4].ok, false)
    equal(results[4].message, "lives should be 99")
    equal(results[4].line, 16)
    equal(results[5].ok, false)
    local none, err = checks.run({ sources = sources, tests = "test(\"x\", function()" })
    equal(none, nil)
    check(err.title, "a typing mistake in the tests is explained")
  end,
}
