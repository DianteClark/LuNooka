local Sprite = require("core.sprite")
local world = require("engine.world")

local RED = { 1, 0, 0, 1 }
local BLUE = { 0, 0, 1, 1 }

local function px(s, f, x, y)
  local r, g, b, a = s:get(f, x, y)
  return string.format("%d%d%d%d", r + 0.5, g + 0.5, b + 0.5, a + 0.5)
end

return {
  pencil_line_and_mirror = function()
    local s = Sprite.new(8, 8)
    s:line(1, 0, 0, 3, 3, RED)
    equal(px(s, 1, 2, 2), "1001")
    s:set(1, 1, 5, BLUE, true)
    equal(px(s, 1, 6, 5), "0011", "mirror draws the other side too")
  end,

  fill_stays_inside = function()
    local s = Sprite.new(6, 6)
    s:rect(1, 0, 0, 5, 5, RED, false)
    equal(s:fill(1, 2, 2, BLUE), 16)
    equal(px(s, 1, 0, 0), "1001", "the edge isn't filled")
    equal(px(s, 1, 3, 3), "0011")
  end,

  undo_and_redo = function()
    local s = Sprite.new(4, 4)
    s:remember("Draw")
    s:set(1, 1, 1, RED)
    equal(s:undo(), "Draw")
    equal(px(s, 1, 1, 1), "0000")
    s:redo()
    equal(px(s, 1, 1, 1), "1001")
  end,

  frames_and_animations = function()
    local s = Sprite.new(4, 4)
    s:set(1, 0, 0, RED)
    s:add_frame(1, true)
    s:add_frame(2, false)
    equal(#s.frames, 3)
    equal(px(s, 2, 0, 0), "1001", "a copied frame")
    s.animations = { { name = "run", from = 2, to = 3 } }
    s.tiles[3] = "solid"
    s:delete_frame(1)
    equal(s.animations[1].from, 1)
    equal(s.tiles[2], "solid", "tile kinds move with their frames")
    local a, b = s:range("run")
    equal(a, 1)
    equal(b, 2)
  end,

  saving_keeps_everything = function()
    local s = Sprite.new(5, 3)
    s:set(1, 4, 2, BLUE)
    s:add_frame(1, false)
    s:set(2, 0, 0, RED)
    s.hitbox = { x = 1, y = 0, w = 3, h = 3 }
    s.animations = { { name = "blink", from = 1, to = 2 } }
    local back = Sprite.from_strip(s:to_strip(), s:meta())
    equal(#back.frames, 2)
    equal(back.w, 5)
    equal(px(back, 1, 4, 2), "0011")
    equal(px(back, 2, 0, 0), "1001")
    equal(back.hitbox.x, 1)
    equal(back.animations[1].name, "blink")
  end,

  resize_keeps_pixels = function()
    local s = Sprite.new(4, 4)
    s:set(1, 3, 3, RED)
    s:resize(8, 8)
    equal(s.w, 8)
    equal(px(s, 1, 3, 3), "1001")
    equal(s.hitbox.w, 8, "a whole-sprite hitbox grows with it")
  end,

  things_use_sprites = function()
    local s = Sprite.new(16, 16)
    s:add_frame(1, false)
    s.hitbox = { x = 4, y = 2, w = 8, h = 14 }
    s.animations = { { name = "walk", from = 1, to = 2 } }
    local w = world.new({
      sources = {
        { name = "Game", text = 'function create() spawn("Hero", 10, 10) spawn("Big", 50, 50) end' },
        { name = "Hero", text = 'sprite = "Hero"' },
        { name = "Big", text = 'sprite = "Hero"\nw = 30' },
      },
      sprites = { Hero = { meta = s:meta() } },
    })
    local hero = w.api.find("Hero")
    equal(hero.w, 8, "the hitbox sets its size")
    equal(hero.h, 14)
    equal(w.api.find("Big").w, 30, "unless the code sets one")
    for _ = 1, 8 do w:step() end
    equal(hero.frame, 2, "the animation plays")
    hero.anim = "jump"
    w:step()
    check(w.error and w.error.text:find("no animation called", 1, true), w.error and w.error.text)
  end,

  missing_sprites_are_explained = function()
    local w = world.new({ sources = { { name = "Game", text = 'sprite = "Hreo"' } },
      sprites = { Hero = { meta = Sprite.new(8, 8):meta() } } })
    check(w.error and w.error.text:find("Did you mean \"Hero\"", 1, true), w.error and w.error.text)
  end,
}
