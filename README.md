# LuNooka

A cozy, code-first 2D game maker. Write your game's objects in Lua, give them
ready-made abilities with `use(...)`, and draw, map, score and share it all in
one place.

LuNooka is young: the Play page and the engine work; the Code, Art, Map,
Sound and Share pages are on their way.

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
with. Change its code and the running game updates straight away.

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
