-- Starting points for new objects. Each one is a few friendly lines that
-- run straight away. NAME is replaced with the object's name.
local templates = {}

templates.order = { "empty", "platformer", "topdown", "pickup", "enemy", "solid" }

templates.empty = {
  label = "Empty",
  about = "Just the events, ready to fill in.",
  code = [[
-- NAME

function create()
end

function update(dt)
end
]],
}

templates.platformer = {
  label = "Platformer hero",
  about = "Runs and jumps, side on. Needs something solid to stand on.",
  code = [[
-- NAME runs with the arrow keys and jumps with Z or Space.
use("platformer", { speed = 90, jump = 230 })
use("camera")

w = 12
h = 16
color = "sky"

function update(dt)
end
]],
}

templates.topdown = {
  label = "Top-down hero",
  about = "Walks in every direction, seen from above.",
  code = [[
-- NAME walks around with the arrow keys.
use("move", { speed = 80 })
use("stay_on_screen")

w = 12
h = 12
color = "mint"

function update(dt)
end
]],
}

templates.pickup = {
  label = "Pickup",
  about = "Something to collect, like a coin or a gem.",
  code = [[
-- NAME is collected when something touches it.
use("bob")

w = 8
h = 8
shape = "circle"
color = "yellow"

function hit(other)
  play("coin")
  destroy()
end
]],
}

templates.enemy = {
  label = "Enemy",
  about = "Chases the player.",
  code = [[
-- NAME chases whatever "target" is set to.
use("follow", { target = "Player", speed = 40 })

w = 12
h = 12
color = "red"

function hit(other)
  if other.is("Player") then
    shake(3)
    play("hit")
  end
end
]],
}

templates.solid = {
  label = "Wall or floor",
  about = "Solid: things stop when they bump into it.",
  code = [[
-- NAME is solid, so things can stand on it.
solid = true

w = 64
h = 12
color = "gray"
]],
}

function templates.make(kind, name)
  local t = templates[kind] or templates.empty
  return (t.code:gsub("NAME", name))
end

return templates
