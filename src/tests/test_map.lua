local Map = require("core.tilemap")
local Sprite = require("core.sprite")
local world = require("engine.world")

-- A tileset: frame 1 solid, 2 one-way, 3 ladder, 4 water.
local function tiles()
  local s = Sprite.new(16, 16)
  for _ = 1, 3 do s:add_frame(#s.frames, false) end
  s.tiles = { "solid", "oneway", "ladder", "water" }
  return { Tiles = { meta = s:meta() } }
end

local function floor_map(kind_frame)
  local m = Map.new(20, 10)
  local v = m:code("Tiles", kind_frame or 1)
  m:rect(2, 0, 8, 19, 8, v) -- a floor along row 8 (y = 128 to 144)
  return m
end

local function make(code, maps, start)
  local w = world.new({ sources = code, sprites = tiles(), maps = maps, start_map = start })
  w.muted = true
  return w
end

local function run(w, n) for _ = 1, n do w:step() end end

return {
  painting_and_filling = function()
    local m = Map.new(5, 5)
    local v = m:code("Tiles", 2)
    equal(m:rect(2, 0, 0, 4, 0, v), 5)
    equal(m:fill(2, 2, 2, v), 20, "fills the empty part")
    local sprite, frame = m:decode(m:get(2, 3, 3))
    equal(sprite, "Tiles")
    equal(frame, 2)
    m:remember("Erase")
    m:set(2, 3, 3, 0)
    equal(m:get(2, 3, 3), 0)
    m:undo()
    equal(m:get(2, 3, 3), v)
  end,

  saving_keeps_everything = function()
    local m = floor_map()
    m:add_object("Hero", 40, 50)
    local back = Map.from_data(m:data())
    equal(back.w, 20)
    equal(back:get(2, 5, 8), m:get(2, 5, 8))
    equal(back.objects[1].name, "Hero")
    back:resize(10, 9)
    equal(back:get(2, 5, 8), m:get(2, 5, 8), "what fits stays")
  end,

  things_land_on_solid_tiles = function()
    local w = make({ { name = "Game", text = "" }, { name = "Ball", text = 'use("gravity")\nh = 10' } },
      { Level = floor_map(1):data() }, "Level")
    w.map.objects = {}
    local ball = w:spawn_thing("Ball", 40, 20)
    w:flush()
    run(w, 120)
    check(not w.error, w.error and w.error.raw)
    equal(ball.y, 128 - 5, "resting on top of the tiles")
    check(ball.on_floor)
    equal(w.api.tile_at(40, 130), "solid")
  end,

  one_way_tiles_let_you_jump_up_through = function()
    local m = floor_map(2)
    local w = make({ { name = "Game", text = "" }, { name = "Ball", text = 'use("gravity")\nh = 10' } },
      { Level = m:data() }, "Level")
    local ball = w:spawn_thing("Ball", 40, 140)
    w:flush()
    ball.vy = -400
    run(w, 3)
    check(ball.y < 128, "went up through")
    run(w, 120)
    equal(ball.y, 128 - 5, "and landed on top")
  end,

  ladders_and_water = function()
    local m = Map.new(10, 10)
    m:rect(2, 2, 0, 2, 9, m:code("Tiles", 3))
    m:rect(2, 6, 0, 6, 9, m:code("Tiles", 4))
    local w = make({ { name = "Game", text = "" }, { name = "Hero", text = 'use("platformer", { sound = false })' } },
      { Level = m:data() }, "Level")
    local hero = w:spawn_thing("Hero", 40, 80)
    w:flush()
    w.input:keypressed("up")
    run(w, 20)
    check(hero.on_ladder, "on the ladder")
    check(hero.y < 80, "climbing up")
    w.input:keyreleased("up")
    hero.x = 104
    run(w, 2)
    check(hero.in_water, "in the water")
  end,

  maps_bring_their_objects_and_go_to_switches = function()
    local a, b = floor_map(), Map.new(10, 5)
    a:add_object("Coin", 30, 30)
    a:add_object("Coin", 60, 30)
    b:add_object("Door", 10, 10)
    local w = make({
      { name = "Game", text = "function entered(name) last = name end" },
      { name = "Coin", text = "" },
      { name = "Door", text = "" },
    }, { First = a:data(), Second = b:data() }, "First")
    equal(w.api.count("Coin"), 2)
    equal(w.game.last, "First")
    local w3 = make({ { name = "Game", text = 'function create() spawn("Door", 1, 1) end' }, { name = "Door", text = "" },
      { name = "Coin", text = "" } }, { First = a:data() }, "First")
    equal(w3.api.count("Door"), 1, "what the Game made at the start stays")
    equal(w3.api.count("Coin"), 2)
    w.api.go_to("Second")
    w:step()
    equal(w.api.count("Coin"), 0, "the old map's things are gone")
    equal(w.api.count("Door"), 1)
    equal(w.api.map.name, "Second")
    local w2 = make({ { name = "Game", text = 'function create() go_to("Secnod") end' } }, { Second = b:data() })
    check(w2.error and w2.error.text:find("Did you mean \"Second\"", 1, true), w2.error and w2.error.text)
  end,

  camera_stays_inside_the_map = function()
    local m = Map.new(40, 12)
    local w = make({ { name = "Game", text = "" }, { name = "Hero", text = 'use("camera", { smooth = 0 })' } },
      { Level = m:data() }, "Level")
    local hero = w:spawn_thing("Hero", 630, 190)
    w:flush()
    run(w, 1)
    equal(w.camera.x, 640 - 320, "stops at the right edge")
    equal(w.camera.y, 12, "and the bottom")
  end,
}
