# LuNooka: notes for AI assistants and contributors

LuNooka is a 2D game maker built on LÖVE 11.5 (LuaJIT). Games are made of objects, prefabs and **behaviours** (Lua files with settings and events). There are no blocks: code is made beginner-friendly instead. The full plan is in `docs/design.md`; read it before large changes.

## Rules

- Target LÖVE 11.5 and LuaJIT only. No Lua 5.3+ syntax (no `//`, no native bitwise operators; use `bit`). `goto` is fine.
- Everything must also run in the web build (love.js): no `love.thread`, no blocking I/O in the main loop, no FFI-only features without a fallback.
- The engine and behaviours only meet through events and the API (design §3.1). Engine code never special-cases a particular behaviour; built-in behaviours use the same API as user ones.
- Limits (resolution, palette, counts, tokens…) always come from the project's limit preset. Never hard-code them.
- One module per file, returning a table. No new globals in engine or editor code.
- Keep the editor UI at native resolution; only game art is pixel-scaled.
- Write for beginners: user-facing text is plain and friendly, and errors say what to do next.

## Workflow

- Milestone 0: commit straight to `main`. From Milestone 1: one branch and pull request per feature, always targeting `main`.
- Run `love src --test` (once tests exist) and launch the app before pushing anything that changes `src/`.
