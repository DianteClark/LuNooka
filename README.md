# LuNooka

A cozy, code-first 2D game maker. Write your game's objects in Lua, give them
ready-made abilities with `use(...)`, and draw, map, score and share it all in
one place.

LuNooka is young, but all six pages work: Play, Code, Art, Map, Sound and
Share.

## How a game works

A game is a set of objects, each one a small Lua file. Inside an object's
file its own values are plain names (`x`, `vx`, `color`), and these events
run when they happen: `create()`, `update(dt)`, `draw()`, `hit(other)` and
`click()`. Ready-made abilities do the common jobs:

```lua
-- Basket.lua
use("move", { speed = 150, only = "x" })
use("stay_on_screen")
color = "orange"
```

The `Game` object starts first and holds values everything can use, like
`game.score`. Every new project starts as a small game, Fruit Drop, to play
with.

The Code page shows the game running beside the code, and updates it as you
type. It suggests names as you go (events, abilities, sounds, colours,
objects, `game.` values), explains every function, points out mistakes on
their line in plain words, and lets you drag numbers to tune the game live.
It has many cursors, find and replace, and search across every object.

The Art page draws sprites pixel by pixel: pencil, eraser, fill, lines,
boxes, circles, mirror drawing, frames with onion skin, named animations and
a hitbox. Use one with `sprite = "Hero"` and play an animation with
`anim = "run"`.

The Map page paints levels with tiles from your sprites. Frames marked on
the Art page as solid, one-way, ladder or water behave that way in the game.
Place things on a map, and move between maps with `go_to("Cave")`.

The Sound page makes sound effects from a few dials (or one click: coin,
jump, hit, explosion…) and songs on a four-track piano roll. Play them with
`play("Zap")` and `music("Theme")`.

The Share page makes a play file (`.love`) anyone with LÖVE can run, a
Windows game (when LuNooka runs on Windows), a cartridge (`.lunooka`) that
others drop onto LuNooka to open and remix, and GIFs and pictures of play.

Games feel good with `tween`, `freeze`, `flash`, `squash` and `burst`;
characters talk with `say`, `talk` and `ask`; and up to four friends play
together on one computer with `down("left", 2)` or `use("move", { player = 2 })`.

Pause and drag back through the last ten seconds, change the code, and carry
on from there. Heatmaps show where players went. A Tests file checks your
game for you (`test`, `wait`, `hold`, `expect`), and jam mode gives you a
theme and a clock.

## Download

The newest build, updated after every change:

- [Windows](https://github.com/DianteClark/LuNooka/releases/latest/download/LuNooka-windows.zip): unzip, open `LuNooka.exe`
- [Mac](https://github.com/DianteClark/LuNooka/releases/latest/download/LuNooka-mac.zip): unzip, right-click `LuNooka.app` → Open
- [Linux](https://github.com/DianteClark/LuNooka/releases/latest/download/LuNooka-linux.AppImage): make it runnable, then open it

## Run it from the code

Install [LÖVE 11.5](https://love2d.org), then from this folder:

```sh
love src          # open LuNooka
love src --test   # run the tests
```

## Build it

```sh
tools/build.sh all   # Windows, macOS, Linux and web, into build/
```

Every push to `main` refreshes the **Latest** release. A `v*` tag makes a numbered release too.

## Licence

MIT. Fonts: Inter, JetBrains Mono and Silkscreen, all under the SIL Open Font Licence
(see `src/assets/fonts`).
