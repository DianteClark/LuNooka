-- What every name in a game means, in plain words. The Code page uses this
-- for suggestions, the hints while typing inside ( ), and hovering.
local abilities = require("engine.abilities")
local palette = require("engine.palette")
local sfx = require("engine.sfx")
local Input = require("engine.input")

local docs = {}

-- kind: event | function | value | field | method | module
local items = {}
docs.items = items

local function add(kind, name, params, about, example, group)
  items[name] = { kind = kind, name = name, params = params, about = about, example = example, group = group }
end

-- Events: functions you write, that LuNooka calls.
add("event", "create", {}, "Runs once, just after this thing appears. Set its starting values here.",
  "function create()\n  lives = 3\nend", "Events")
add("event", "update", { "dt" }, "Runs every frame (60 times a second). dt is how long the frame took, in seconds.",
  "function update(dt)\n  x = x + 30 * dt\nend", "Events")
add("event", "draw", {}, "Draws this thing yourself, instead of its usual shape. Call draw_self() to draw that too.",
  "function draw()\n  draw_self()\n  text(\"Hi!\", x, y - 16, \"white\", \"center\")\nend", "Events")
add("event", "hit", { "other" }, "Runs when this thing starts touching another. `other` is the thing it touched.",
  "function hit(other)\n  if other.is(\"Coin\") then\n    other.destroy()\n  end\nend", "Events")
add("event", "entered", { "map" }, "For the Game: runs when a map starts, with its name.",
  "function entered(map)\n  print(\"Now in \" .. map)\nend", "Events")
add("event", "click", {}, "Runs when this thing is clicked with the mouse.",
  "function click()\n  destroy()\nend", "Events")

-- Things.
add("function", "spawn", { "name", "x", "y", "values" }, "Makes a new thing from an object, at x, y. Gives it back, so you can change it.",
  "local coin = spawn(\"Coin\", 40, 20)", "Things")
add("function", "find", { "name" }, "The first thing made from this object, or nil if there isn't one.",
  "local player = find(\"Player\")", "Things")
add("function", "all", { "name" }, "A list of every thing made from this object. Leave the name out for everything.",
  "for _, coin in ipairs(all(\"Coin\")) do\n  coin.destroy()\nend", "Things")
add("function", "count", { "name" }, "How many things there are of this object.", "if count(\"Enemy\") == 0 then\n  play(\"powerup\")\nend", "Things")
add("method", "destroy", {}, "Removes this thing from the game. other.destroy() removes another.", "destroy()", "Things")
add("method", "is", { "name" }, "True if this thing was made from that object.", "if other.is(\"Player\") then ... end", "Things")
add("method", "touching", { "name" }, "The thing of that object this one is touching right now, or nil.",
  "if touching(\"Water\") then\n  vx = vx * 0.5\nend", "Things")
add("method", "distance_to", { "other" }, "How far away another thing is, in pixels.", "if distance_to(find(\"Player\")) < 40 then ... end", "Things")
add("method", "angle_to", { "other" }, "Which way another thing is, in degrees (0 is right, 90 is down).",
  "angle = angle_to(find(\"Player\"))", "Things")
add("method", "move_toward", { "x", "y", "speed" }, "Sets this thing's speed so it heads for x, y.",
  "move_toward(mouse.x, mouse.y, 80)", "Things")
add("method", "use", { "ability", "options" }, "Gives this thing a ready-made ability. Options go in { }.",
  "use(\"platformer\", { jump = 260 })", "Things")
add("method", "has", { "ability" }, "True if this thing uses that ability.", "if has(\"gravity\") then ... end", "Things")
add("method", "draw_self", {}, "Inside draw(): draws the thing's usual shape.", "function draw()\n  draw_self()\nend", "Drawing")
add("function", "restart", {}, "Starts the whole game again from the beginning.", "if pressed(\"start\") then\n  restart()\nend", "Things")

-- Game feel.
add("function", "tween", { "thing", "values", "seconds", "ease", "done" }, "Glides values to new ones over time. Eases: smooth, linear, in, out, back, overshoot, bounce, elastic.",
  "tween(me, { y = y - 20, alpha = 0 }, 0.4, \"out\")", "Game feel")
add("function", "ease", { "name", "t" }, "How far along an ease is at t (0 to 1). Handy in draw().", "local k = ease(\"bounce\", t)", "Game feel")
add("function", "freeze", { "seconds" }, "Stops everything for a moment: a tiny pause makes big hits feel big.", "freeze(0.06)", "Game feel")
add("function", "flash", { "thing", "color", "seconds" }, "Lights a thing up for a moment, like when it's hit.", "flash(me, \"white\", 0.1)", "Game feel")
add("function", "squash", { "thing", "amount", "seconds" }, "Squishes a thing and lets it spring back. Negative stretches it.", "squash(me, 0.3)", "Game feel")
add("function", "burst", { "x", "y", "color", "count" }, "A puff of particles. Or burst(x, y, { color, count, speed, size, life, gravity }).",
  "burst(x, y, \"yellow\", 12)", "Game feel")
add("value", "me", nil, "This thing itself, to hand to tween(), flash(), squash() and friends.", "flash(me)", "Things")

-- Talking.
add("function", "say", { "text", "who", "done" }, "Shows words in a box at the bottom. The game waits until the player presses A or Enter.",
  "say(\"Hello!\", \"Cat\")", "Talking")
add("function", "talk", { "script", "done" }, "Says several lines. Start a line with a name and a colon to say who's talking.",
  "talk([[\n  Cat: Hello!\n  You: Hi, Cat.\n]])", "Talking")
add("function", "ask", { "question", "choices", "done" }, "Asks a question with choices. done(number, text) gets the one picked.",
  "ask(\"Want a fish?\", { \"Yes\", \"No\" }, function(choice)\n  if choice == 1 then play(\"coin\") end\nend)", "Talking")
add("function", "talking", {}, "True while words are showing.", "if not talking() then ... end", "Talking")

-- Tests (only in the Tests file).
add("function", "test", { "name", "fn" }, "In the Tests file: a check of your game. Each test gets a fresh game.",
  "test(\"jumping works\", function()\n  tap(\"a\")\n  wait(0.2)\n  expect(find(\"Hero\").vy < 0)\nend)", "Tests")
add("function", "expect", { "check", "message" }, "In a test: says what should be true. If it isn't, the test fails with your message.",
  "expect(game.score == 1, \"catching a fruit should score\")", "Tests")
add("function", "wait", { "seconds" }, "In a test: lets the game run for a while (very fast, unseen).", "wait(1)", "Tests")
add("function", "hold", { "button" }, "In a test: holds a button down, until let_go().", "hold(\"right\")", "Tests")
add("function", "let_go", { "button" }, "In a test: lets go of a held button.", "let_go(\"right\")", "Tests")
add("function", "tap", { "button" }, "In a test: presses a button for one frame.", "tap(\"a\")", "Tests")

-- Maps.
add("function", "go_to", { "map" }, "Goes to another map from the Map page. Everything there now goes; the new map's things appear.",
  "if touching(\"Door\") then\n  go_to(\"Cave\")\nend", "Maps")
add("function", "tile_at", { "x", "y" }, "What kind of tile is at a point: \"solid\", \"oneway\", \"ladder\", \"water\" or nil.",
  "if tile_at(x, y + 10) == \"water\" then ... end", "Maps")
add("value", "map", nil, "The map that's showing: map.name, map.width, map.height (in pixels), map.tile. nil without a map.",
  "if map.name == \"Cave\" then ... end", "Maps")

-- Time.
add("function", "after", { "seconds", "fn" }, "Runs a function once, after a number of seconds.",
  "after(2, function()\n  destroy()\nend)", "Time")
add("function", "every", { "seconds", "fn" }, "Runs a function over and over, every few seconds.",
  "every(1, function()\n  spawn(\"Enemy\", 0, 50)\nend)", "Time")
add("function", "cancel", { "timer" }, "Stops a timer made by after() or every().", "cancel(spawner)", "Time")
add("value", "time", nil, "Seconds since the game started.", "y = 50 + sin(time * 3) * 10", "Time")
add("value", "ticks", nil, "How many frames since the game started (60 a second).", "if ticks % 60 == 0 then ... end", "Time")

-- Buttons.
add("function", "down", { "button", "player" }, "True while a button is held. Buttons: left, right, up, down, a, b, start (or any key, like \"space\"). Add a player number (1 to 4) for couch co-op.",
  "if down(\"left\") then\n  x = x - 2\nend", "Buttons")
add("function", "pressed", { "button", "player" }, "True only in the frame a button is pressed.", "if pressed(\"a\") then\n  play(\"jump\")\nend", "Buttons")
add("function", "released", { "button", "player" }, "True only in the frame a button is let go.", "if released(\"a\") then ... end", "Buttons")
add("value", "mouse", nil, "The mouse: mouse.x, mouse.y, and mouse.down, mouse.pressed, mouse.released.",
  "if mouse.pressed then\n  spawn(\"Star\", mouse.x, mouse.y)\nend", "Buttons")

-- Sound and feel.
add("function", "play", { "sound", "volume", "pitch" }, "Plays a sound: your own from the Sound page, or a ready-made one: " .. table.concat(sfx.ORDER, ", ") .. ".",
  "play(\"coin\")", "Sound and feel")
add("function", "music", { "song", "volume" }, "Plays a song from the Sound page, over and over. Playing the same song again carries on.",
  "function create()\n  music(\"Theme\")\nend", "Sound and feel")
add("function", "stop_music", {}, "Stops the music.", "stop_music()", "Sound and feel")
add("function", "shake", { "power", "seconds" }, "Shakes the screen. Great for hits and explosions.", "shake(4, 0.3)", "Sound and feel")

-- Drawing.
add("function", "text", { "text", "x", "y", "color", "align", "size" }, "Writes text. align: \"left\", \"center\" or \"right\". size: 1, 2, 3...",
  "text(\"Score \" .. game.score, 4, 4, \"white\")", "Drawing")
add("function", "rect", { "x", "y", "w", "h", "color", "outline" }, "Draws a rectangle from its top-left corner. outline = true for just the edge.",
  "rect(10, 10, 40, 20, \"sky\")", "Drawing")
add("function", "circle", { "x", "y", "radius", "color", "outline" }, "Draws a circle around x, y.", "circle(x, y, 8, \"yellow\")", "Drawing")
add("function", "line", { "x1", "y1", "x2", "y2", "color" }, "Draws a line between two points.", "line(0, 0, 100, 50, \"pink\")", "Drawing")

-- Maths.
add("function", "random", { "a", "b" }, "random() is 0 to 1. random(6) is 1 to 6. random(5, 10) is 5 to 10.", "x = random(10, 300)", "Maths")
add("function", "pick", { "list" }, "One item from a list, chosen at random.", "color = pick({ \"red\", \"blue\" })", "Maths")
add("function", "clamp", { "value", "low", "high" }, "Keeps a number between low and high.", "x = clamp(x, 0, game.width)", "Maths")
add("function", "lerp", { "a", "b", "t" }, "The number part-way from a to b (t = 0.5 is halfway).", "x = lerp(x, target, 0.1)", "Maths")
add("function", "sign", { "value" }, "1 if positive, -1 if negative, 0 if zero.", "vx = sign(vx) * 50", "Maths")
add("function", "round", { "value" }, "The nearest whole number.", "text(round(time), 4, 4)", "Maths")
add("function", "abs", { "value" }, "The number without its minus sign.", "if abs(vx) < 1 then ... end", "Maths")
add("function", "floor", { "value" }, "Rounds down to a whole number.", "floor(3.7) -- 3", "Maths")
add("function", "ceil", { "value" }, "Rounds up to a whole number.", "ceil(3.2) -- 4", "Maths")
add("function", "min", { "a", "b" }, "The smaller number.", "lives = min(lives + 1, 5)", "Maths")
add("function", "max", { "a", "b" }, "The bigger number.", "lives = max(0, lives - 1)", "Maths")
add("function", "sqrt", { "value" }, "The square root.", "sqrt(16) -- 4", "Maths")
add("function", "sin", { "angle" }, "Sine, with the angle in radians. Good for waves.", "y = 50 + sin(time * 2) * 20", "Maths")
add("function", "cos", { "angle" }, "Cosine, with the angle in radians.", "x = 50 + cos(time) * 20", "Maths")
add("function", "atan2", { "y", "x" }, "The angle (in radians) pointing at x, y.", "atan2(dy, dx)", "Maths")
add("value", "pi", nil, "π, about 3.14159.", "angle = pi / 2", "Maths")

-- Other.
add("value", "game", nil, "The Game object. Its values work everywhere: game.score, game.width, game.height...",
  "game.score = game.score + 1", "Other")
add("value", "camera", nil, "Where the view is: camera.x, camera.y. The camera ability moves it for you.",
  "camera.x = camera.x + 1", "Other")
add("function", "print", { "..." }, "Shows a message in the Play page's Messages, to check what's happening.",
  "print(\"x is\", x)", "Other")
add("function", "tostring", { "value" }, "Turns anything into text.", "text(tostring(lives), 4, 4)", "Other")
add("function", "ipairs", { "list" }, "Goes through a list in order, for a `for` loop.", "for i, coin in ipairs(all(\"Coin\")) do ... end", "Other")
add("function", "pairs", { "table" }, "Goes through every key and value of a table.", "for k, v in pairs(t) do ... end", "Other")

-- Each thing's own values.
local FIELD_ABOUT = {
  x = "Across, in pixels: the middle of the thing.",
  y = "Down, in pixels: the middle of the thing.",
  w = "How wide it is.",
  h = "How tall it is.",
  vx = "Speed across, in pixels per second (negative is left).",
  vy = "Speed down, in pixels per second (negative is up).",
  color = "Its colour, by name (\"coral\") or \"#ff8800\".",
  shape = "\"box\" or \"circle\".",
  sprite = "The name of a sprite from the Art page, to draw instead of a shape. Its hitbox sets the size.",
  anim = "Which animation the sprite plays, like \"run\". false stops it, so `frame` decides.",
  frame = "Which frame of the sprite is showing (1 is the first).",
  anim_speed = "How fast the animation plays (2 is twice as fast).",
  tint = "A colour to tint the sprite with.",
  solid = "true makes other things stop when they bump into it, like a floor or a wall.",
  ghost = "true lets it pass through solid things.",
  visible = "false hides it.",
  layer = "Things on a bigger layer are drawn on top.",
  angle = "How far it's turned, in degrees.",
  scale = "How big it's drawn (2 is twice the size).",
  alpha = "See-through: 1 is solid, 0 is invisible.",
  flip = "true faces it the other way.",
  on_floor = "true when it's standing on something solid.",
  on_wall = "true when it's against a wall.",
  on_ceiling = "true when it's bumped its head.",
  on_ladder = "true when it's on a ladder tile.",
  in_water = "true when it's in a water tile.",
  name = "Which object it was made from, like \"Coin\".",
  id = "A number that's different for every thing.",
}
docs.FIELD_ORDER = { "x", "y", "w", "h", "vx", "vy", "color", "shape", "sprite", "anim", "frame", "anim_speed",
  "tint", "solid", "ghost", "visible", "layer",
  "angle", "scale", "alpha", "flip", "on_floor", "on_wall", "on_ceiling", "on_ladder", "in_water", "name", "id" }
for _, f in ipairs(docs.FIELD_ORDER) do add("field", f, nil, FIELD_ABOUT[f], nil, "Its values") end
docs.GAME_FIELDS = {
  width = "How wide the game screen is, in pixels.",
  height = "How tall the game screen is, in pixels.",
  background = "The colour behind everything.",
}

-- Things you can write after a dot on another thing: other.destroy().
docs.METHODS = { "destroy", "is", "touching", "distance_to", "angle_to", "move_toward", "use", "has", "draw_self" }
docs.EVENTS = { "create", "update", "draw", "hit", "click", "entered" }

-- Which argument of which function is a name of something, inside quotes.
docs.STRING_ARGS = {
  use = { "ability" }, has = { "ability" },
  spawn = { "object" }, find = { "object" }, all = { "object" }, count = { "object" }, is = { "object" },
  touching = { "object" },
  play = { "sound" },
  go_to = { "map" },
  music = { "song" },
  down = { "button" }, pressed = { "button" }, released = { "button" },
  hold = { "button" }, let_go = { "button" }, tap = { "button" },
  text = { nil, nil, nil, "color", "align" },
  tween = { nil, nil, nil, "ease" }, ease = { "ease" }, flash = { nil, "color" }, burst = { nil, nil, "color" }, rect = { nil, nil, nil, nil, "color" },
  circle = { nil, nil, nil, "color" }, line = { nil, nil, nil, nil, "color" },
}
-- Values that take a name in quotes: color = "...".
docs.STRING_FIELDS = { color = "color", background = "color", shape = "shape", target = "object",
  sprite = "sprite", anim = "anim", tint = "color" }

docs.CHOICES = {
  ability = abilities.ORDER,
  sound = sfx.ORDER,
  button = Input.ORDER,
  color = palette.order,
  shape = { "box", "circle" },
  align = { "left", "center", "right" },
  ease = require("engine.feel").EASE_ORDER,
}

-- What a choice means, for the suggestion list.
function docs.choice_about(kind, name)
  if kind == "ability" then return abilities[name] and abilities[name].about
  elseif kind == "sound" then return "A ready-made sound"
  elseif kind == "button" then
    local b = Input.BUTTONS[name]
    return b and ("Keys: " .. table.concat(b.keys, ", "))
  elseif kind == "color" then return palette.hex[name]
  end
end

-- The options of an ability, as { name, default, about } in a steady order.
function docs.ability_options(name)
  local a = abilities[name]
  if type(a) ~= "table" or not a.options then return {} end
  local out = {}
  for k, spec in pairs(a.options) do out[#out + 1] = { name = k, default = spec[1], about = spec[2] } end
  table.sort(out, function(x, y) return x.name < y.name end)
  return out
end

-- "spawn(name, x, y, values)"
function docs.signature(name)
  local it = items[name]
  if not it or not it.params then return name end
  return name .. "(" .. table.concat(it.params, ", ") .. ")"
end

return docs
