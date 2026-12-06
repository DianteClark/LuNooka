# LuNooka

A cozy, code-first 2D game maker. Write your game's objects in Lua, give them
ready-made abilities with `use(...)`, and draw, map, score and share it all in
one place.

LuNooka is at the very start: the app shell is in place, and the six pages
(Play, Code, Art, Map, Sound, Share) are on their way.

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

MIT. Fonts: Inter and JetBrains Mono, both under the SIL Open Font Licence
(see `src/assets/fonts`).
