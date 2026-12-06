-- The little game every new project starts with: Fruit Drop.
return {
  order = { "Game", "Basket", "Fruit" },
  files = {
    Game = [[
-- The Game starts first, and there's only one.
-- Its values work everywhere else as game.score, game.lives...

function create()
  background = "navy"
  score = 0
  lives = 3
  spawn("Basket", game.width / 2, game.height - 14)

  -- A new fruit every 0.8 seconds.
  every(0.8, function()
    if lives > 0 then
      spawn("Fruit", random(12, game.width - 12), -8)
    end
  end)
end

function update(dt)
  if lives == 0 and pressed("start") then
    restart()
  end
end

-- Things drawn here stay put on the screen.
function draw()
  text("Score " .. score, 6, 6)
  text("Lives " .. lives, game.width - 6, 6, "pink", "right")
  if lives == 0 then
    text("Game over!", game.width / 2, 66, "yellow", "center", 2)
    text("Press Enter to play again", game.width / 2, 96, "white", "center")
  end
end
]],
    Basket = [[
-- The basket slides left and right to catch fruit.
use("move", { speed = 150, only = "x" })
use("stay_on_screen")

w = 36
h = 10
color = "orange"

function update(dt)
  if game.lives == 0 then
    vx = 0
  end
end
]],
    Fruit = [[
-- Fruit falls from the sky. Catch it!
use("gravity", { strength = 110 })

shape = "circle"
w = 10
h = 10
color = pick({ "red", "yellow", "mint", "pink" })

function hit(other)
  if other.is("Basket") then
    game.score = game.score + 1
    play("coin")
    burst(x, y, color, 10)
    squash(other, 0.3)
    destroy()
  end
end

function update(dt)
  if y > game.height + 8 then
    game.lives = max(0, game.lives - 1)
    play("hit")
    shake(3)
    destroy()
  end
end
]],
  },
}
