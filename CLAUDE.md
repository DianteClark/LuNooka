# LuNooka: notes for AI assistants and contributors

LuNooka is a cozy, code-first 2D game maker built on LÖVE 11.5 (LuaJIT). The app has six pages (Play, Code, Art, Map, Sound, Share); games are made of objects written in Lua, with ready-made abilities you `use(...)`.

## Layout

- `src/` is the LÖVE app root (`love src` runs it, `love src --test` runs the tests).
- `src/ui/` is LuNooka's own immediate-mode UI toolkit (`require("ui")`); `src/ui/theme.lua` holds colours, fonts and sizes.
- `src/app/` is the editor: `app.lua` (shell), `commands.lua` (every action, shared by menus, shortcuts and the command palette), `pages/` (one file per page), `code/` (the code editor widget and `assist.lua`, which works out suggestions, hints and hover help without drawing anything).
- `src/core/` holds things that aren't UI: projects, undo history, the starter game and object templates, `textbuffer.lua` (text with many cursors and undo), `lualex.lua` (Lua tokens, line by line) `sprite.lua` (pixels, frames, animations and undo for the Art page) `tilemap.lua` (tile layers and placed objects for the Map page) `export.lua` (packing games to share, and opening shared ones) and `jam.lua` (jam themes and clocks).
- `src/engine/` runs games: `world.lua` (things, events, physics, the game API), `abilities.lua` (`use(...)`), `sandbox.lua` (safe, guarded game code), `errors.lua` (plain-words errors), `docs.lua` (what every name means, for the Code page), `synth.lua` (sounds and songs as plain numbers), `sfx.lua` (playing them), `feel.lua` (tweens, freeze, flash, squash, particles), `dialogue.lua` (say, talk, ask) and `checks.lua` (game tests from a project's Tests file). It never touches editor UI.
- `src/player/` is the small player packed into every shared game (with `engine/`, `core/tilemap.lua` and `util/serialize.lua`), so keep those free of editor code.
- `src/util/` holds small helpers (serialising, settings, files, `zip.lua`, `gif.lua`).
- `src/tests/` holds the tests. `tools/build.sh` makes the builds; CI runs both.

## Rules

- Target LÖVE 11.5 and LuaJIT only. No Lua 5.3+ syntax (no `//`, no native bitwise operators; use `bit`). `goto` is fine.
- Everything must also run in the web build (love.js): no `love.thread`, no blocking I/O in the main loop, no FFI-only features.
- One module per file, returning a table. No new globals.
- Add editor actions through `app/commands.lua`, so menus, shortcuts and the command palette stay in sync.
- Use theme colours, fonts and sizes (`ui.theme`), never literal values, in editor UI code.
- Keep the editor UI crisp at native resolution; only game art is pixel-scaled.
- Write for beginners: user-facing text is short, plain and friendly; errors say what to do next.

## Workflow

- Foundations (Milestone 0): commit straight to `main`. After that: one branch and pull request per feature, always targeting `main`.
- Run `love src --test` and launch the app before pushing anything that changes `src/`.
