# LuNooka design

*A 2D game maker where your game is always running, everything is made of behaviours, and code is friendly enough for a first game and deep enough for a big one.*

Status: draft for review · December 2026 · built with LÖVE 11.5 (Lua)

---

## 1. What LuNooka is

LuNooka is an all-in-one 2D game maker: sprites, maps, sound, music, code and export in one app. It keeps what makes PICO-8 magical, **the tiny distance between an idea and seeing it run**, and leaves behind its cramped costume. Under the hood it's organised like a big engine, but that structure stays out of sight until you want it.

**Who it's for**

- **First-timers** (about 10 years old and up): make a small game in an afternoon, writing little or no code, and learn real code one small step at a time.
- **Hobbyists**: finish games, not just prototypes. Menus, saving, controllers and export are built in.
- **Experienced developers**: plain Lua, a proper code editor, a debugger, and a project structure that stays tidy at 200 objects.

**What it isn't**: a 3D engine, or a tool for one genre. Any 2D genre should fit: platformer, top-down adventure, shoot-'em-up, puzzle, sports, fighter, card game, visual novel, idle, tactics, and so on.

---

## 2. Five ideas that guide every decision

1. **The game is always running.** The scene view *is* your game, live. Place a slime and it starts patrolling. Change a number and you see the effect at once. Pause, move things, step back a few seconds, carry on.
2. **One scene, everything in place.** Click anything in your game and all of it is right there: its behaviours, settings, code and prefab. Sprite, sound and music editors are tools you visit, not places your game is scattered across.
3. **Simple first, depth on request.** The default view is calm. Layers, code, overrides, the debugger and limits are always there, but they appear when you reach for them. A ten-year-old and a professional use the same tool and see different amounts of it.
4. **Limits are an optional creative tool.** Presets (Tiny, Handheld, Workstation, Custom, Unlimited) help focus and suit game jams. They're a setting, not the app's identity.
5. **Finished games, not just prototypes.** Title screens, menus, saving, settings, controller support and export are built in or one prefab away. The boring last 20% should be the easy part.

---

## 3. How a game is put together

There are four layers, and each one only talks to the one below it.

```mermaid
flowchart TB
  S["Scenes<br/><small>levels, menus, rooms</small>"] --> O
  O["Objects<br/><small>things placed in a scene</small>"] --> P
  P["Prefabs<br/><small>saved objects to reuse</small>"] -.-> B
  O --> B["Behaviours<br/><small>abilities with settings, built-in or yours</small>"]
  B --> E["The engine<br/><small>runs the loop, draws, collides, reads input, calls behaviours</small>"]
```

| Layer | What it is | Example |
| --- | --- | --- |
| **Engine** | The base code: the loop that runs 60 times a second. It draws, moves things, checks collisions, reads buttons, plays sound, changes scenes, and **calls behaviours at fixed moments**. It knows nothing about slimes or coins. | – |
| **Behaviours** | One small ability, with settings shown in the Inspector. Built-in ones and your own are written exactly the same way. | Fall, Patrol, Dialogue, Bouncy |
| **Prefabs** | A saved object: a list of behaviours and their settings, plus a sprite. Reuse it anywhere; edit it once. | Apple, Slime, Shopkeeper |
| **Objects** | Things placed in a scene. Usually a copy of a prefab, perhaps with a few settings **overridden**. | the slime by the bridge |
| **Scenes** | A level, menu or room: a map, its objects and its own scene behaviours. | Meadow, Title, Cave |

### 3.1 Why nothing tangles: the contract

The engine and behaviours meet in exactly two places:

- **Events** the engine calls on behaviours, a short fixed list (§5.2).
- **Functions** behaviours call on the engine, the API (§6).

Neither reaches into the other's insides. A new behaviour can't break the engine, and an engine update can't break your behaviours. These safety rails keep big projects healthy:

1. **No accidental globals.** A behaviour's variables belong to it. Writing to a name that isn't declared (`scroe = 1`) is an error with "did you mean `score`?". Shared values live in **Game data** (§3.5), on purpose.
2. **Each behaviour has its own state.** Two behaviours on one object can't overwrite each other's variables.
3. **Messages instead of reaching in.** `send(door, "open")`, `broadcast("level_won")`. Objects don't need to know about each other, so deleting or renaming one doesn't break ten others.
4. **Failures stay contained.** A behaviour that errors switches itself off, the problem appears in plain words, and the rest of the game keeps running.
5. **A predictable order.** Every frame: input → `update` on every object (in layer order) → movement and collisions → `draw`. Same order, every frame.
6. **Names are checked.** The editor knows every scene, prefab, sprite, sound, marker, tag and Game data variable. A misspelt one is underlined before you play.

### 3.2 Behaviours

A behaviour is one Lua file. It declares its settings, then says what happens at certain moments.

```lua
-- behaviours/Bouncy.lua
-- Bounces whatever lands on it.

settings {
  height = { 3, "How high, in tiles", min = 1, max = 12 },
}

function on.touch(self, other)
  if other:has("Player") then
    jump(other, self.height)
  end
end
```

- **Settings** appear in the Inspector with a suitable control (slider, checkbox, list, colour, prefab picker, route drawn on the map…), and each object can have its own values.
- **Built-in behaviours** (Move with arrows, Platformer, Fall, Patrol, Follow, Shoot, Spawn, Health, Hurt on touch, Collectible, Dialogue, Go to, Show text, Button…) are ordinary behaviour files shipped with LuNooka. They're **read-only, but you can always open one to see how it works.**
- **Make my own copy**: right-click any behaviour → *Make my own copy*. You get its real code as one of your behaviours, ready to change. This is how people learn to code in LuNooka: by reading and changing small, working examples.
- **New script**: Add behaviour → *New script* starts a behaviour file with the most common events already written out and switched off (commented), to fill in.

### 3.3 Prefabs and overrides

A prefab isn't code. It's saved data, like a recipe card:

```lua
-- prefabs/Slime.lua
return {
  sprite = "slime",
  tags = { "enemy" },
  behaviours = {
    { "Patrol", speed = 30 },
    { "Health", hp = 3 },
    { "Hurt on touch", damage = 1 },
  },
}
```

- Every slime placed in a scene **points at** the card. Change the card, and every slime changes.
- An object can **override** any setting. In the Inspector, overridden values are bold, with a reset button. Slime A has a fast patrol; slime B has a different **route**, drawn as points on the map. Same prefab, same behaviour, different settings.
- An object can also **add** behaviours of its own, or **switch off** one from its prefab.
- **Save as prefab** turns any object into a prefab. **Use prefab…** turns an object into a copy of one.
- Prefabs can hold several pieces (a car with wheels, a boss with arms) as child objects.

### 3.4 Objects, layers and markers

- An object has a position, a sprite (optional), tags, and a list of behaviours.
- **World layers** scroll with the camera. **Screen layers** don't, which is where score text, hearts and buttons go. The HUD is made of ordinary objects; there's no separate system for it.
- A **Marker** is an invisible, named spot ("cave entrance", "boss spawn"), used for travel and spawning.

### 3.5 Game data

One place declares the values the whole game shares:

```lua
-- data.lua
score = 0
lives = 3
best = 0   -- save: kept between plays
```

Suggestions know these names, typos are caught, the debugger shows them live, and anything marked `save` is stored automatically.

### 3.6 Scenes and travel

- A scene has a tile map (layers, collision), objects, its own **scene behaviours** (e.g. "Start music", "Camera follows player"), and settings (size, background, gravity).
- **Travel**: `go_to("Cave", "entrance")` goes to a scene and puts the player at a marker. In the Inspector, the **Go to** behaviour does the same with two pickers. Both names autocomplete and are checked.
- **PICO-8 scenes**: a special scene type where you draw everything yourself with `_init`, `_update` and `_draw`, using PICO-8's functions and shorthand. Great for PICO-8 fans and for learning; it can live alongside normal scenes in one game.

### 3.7 Collision

- **Hitboxes belong to sprites.** When you draw a sprite you're also drawing its hitbox, which by default covers the whole sprite and can be adjusted per frame in the sprite editor.
- **Tiles** can be solid, one-way, ladder, water or hazard, painted on the map or set per tile in the tileset.
- Code **never checks for collisions**. The engine reports them: `on.touch(self, other)` when two objects meet, `on.untouch` when they part, `on.bump(self, side)` when something hits a wall.

---

## 4. The editor

### 4.1 The live game view

The **Scene** page is built around a view that runs the game while you edit.

- **Edit mode (paused)**: the world is frozen at its starting state; you place and move things, paint tiles and set values.
- **Running in place**: press Space (or ▶) and the scene runs right there. Click an object to inspect it while it moves. Changes to settings or code apply instantly. A cleanly separated **edit state** and **play state** mean nothing you see while running overwrites your saved scene unless you choose *Keep these changes*.
- **Rewind**: step back a few seconds of play, to see what just happened.
- **Full play**: F5 plays the whole game from the start screen, in a window or beside the editor.

### 4.2 Layout

The defaults are calm, and every panel can be moved, resized or hidden.

- **Scene** (the centre of everything): the live view, layers, objects, Inspector.
- **Code**: every behaviour in the project in folders, with search, tabs and a split view. Each behaviour lists **which objects use it**.
- **Art**: sprite editor (with hitboxes and animations), tilesets.
- **Sound** and **Music**: sound effects and a tracker.
- **Game**: Game data, project settings, limits, export.

One click always leads from a thing to its code (Inspector → *Edit code*), and from code to the things using it.

### 4.3 The Inspector

Selecting an object shows:

- its **prefab** (and what's overridden);
- its **behaviours**, as cards with their settings, an on/off switch, and *Open code* and *Make my own copy*;
- **Add behaviour**: built-ins by category, your own, *New script*.

---

## 5. Writing code

### 5.1 The idea

Everything is code underneath, but a beginner can make a small game writing almost none. Each time they want something new, they're one small step from the code that does it. Pros use exactly the same events and functions. There's no "beginner version", just a smaller slice of the same thing.

### 5.2 Events (what the engine calls)

| Event | When |
| --- | --- |
| `on.start(self)` | The object appears |
| `on.update(self, dt)` | Every frame |
| `on.draw(self)` | Drawing; only for custom drawing |
| `on.touch(self, other)` / `on.untouch` | Starts / stops touching another object |
| `on.bump(self, side)` | Hits a wall or solid tile |
| `on.press(self, button)` / `on.release` | A button is pressed or let go |
| `on.talk(self, by)` | The player presses action next to it |
| `on.click(self)` | Clicked or tapped (buttons, menus) |
| `on.offscreen(self)` | Leaves the screen |
| `on.every(seconds, fn)` | A repeating timer (set up in `start`) |
| `on.message(self, name, ...)` | Something sent it a message |
| `on.remove(self)` | It's about to disappear |

Events can **wait**, so sequences read top to bottom:

```lua
function on.talk(self, player)
  say("Psst. Want a secret?")
  wait(0.5)
  walk_to(self, "behind the tree")
  say("Over here!")
end
```

### 5.3 The API, at a glance

The names are short and read like English, and each one has a one-line explanation in hover help.

- **Moving:** `move`, `move_to`, `walk_to`, `jump`, `stop`, `face`, `follow`
- **Things:** `spawn("Apple", x, y)`, `remove`, `find("Basket")`, `all("enemy")`, `other:has("Player")`, `other:is("enemy")`
- **Talking:** `say`, `ask("Buy it?", "Yes", "No")`, `show_text`
- **Game:** `go_to(scene, marker)`, `restart`, `save`, `load`, `pause`
- **Time:** `wait`, `on.every`, `tween(self, { x = 100 }, 0.5)`
- **Messages:** `send(obj, "name", ...)`, `broadcast("name", ...)`
- **Effects:** `shake`, `flash`, `fade_out`, `fade_in`, `play("jump")`, `music("theme")`
- **Maths:** `random`, `chance(30)`, `clamp`, `distance`, `lerp`
- **Behaviours from code:** `self.patrol.speed = 60`, `self.patrol.on = false`
- **PICO-8 names** inside PICO-8 scenes (and wherever they don't clash): `btn`, `spr`, `rnd`, `flr`…

### 5.4 Help for beginners

- **The editor knows your game's names.** Scenes, prefabs, sprites, sounds, markers, tags and Game data all appear in suggestions. Misspelt ones are underlined straight away.
- **Name chips**: in code, `"Basket"` shows as a chip; click it to pick from everything it could be. It reads like code and works like a drop-down.
- **Insert menu**: *Insert ▸ When it touches… ▸ Basket* writes the event with the check already filled in. You learn the shapes by watching them appear.
- **Explain this line**: a plain-English sentence for any line ("When this touches the Basket, add 1 to score and remove this").
- **Values beside the code** while the game runs.
- **Errors in plain words**, with the fix when there's an obvious one ("`circfil` isn't a function. Did you mean `circfill`?").
- **Recipes**: commented snippets with blanks (jump, double jump, enemy that chases, coin counter, shop, save/load, title screen).
- **Lessons**: a course that builds real games, from "change this number" to a finished game, with checks that tick off as you go.

### 5.5 Help for speed

- A real code editor: suggestions, snippets, multiple cursors, folding, rename, format, go to definition, **Ctrl+P go to anything**, project-wide search.
- **Debugger**: breakpoints, step, values at that moment, and the line glowing as it runs.
- **Tags, messages, tweens, timers** and plain Lua modules (`require("helpers")`) for shared code.
- **Hot reload**: change a behaviour while playing and only that behaviour reloads.

---

## 6. Worked example: Fruit Drop

A first-timer's afternoon.

1. **Draw** a basket and an apple. Their hitboxes are the whole sprite by default.
2. **Basket** prefab: add **Move with arrows** (left/right only). **Apple** prefab: add **Fall** (speed 60).
3. **Spawner**: an empty object with **Spawn**: "make an *Apple* every *1* second at a random x across the top".
4. **Press Space**: apples rain down, the basket moves. No code yet.
5. **Catching**: Apple → Add behaviour → *New script*:

   ```lua
   -- Apple: catching and missing.
   function on.touch(self, other)
     if other:is("Basket") then
       score = score + 1
       remove(self)
     end
   end

   function on.offscreen(self)
     lives = lives - 1
     remove(self)
   end
   ```

6. **Game data**: `score = 0`, `lives = 3`.
7. **Score on screen**: a text object on the screen layer with **Show text**: `Score: {score}   Lives: {lives}`.
8. **Game over**: one more line in the Apple script: `if lives == 0 then go_to("Game over") end`.

That's a real game in about ten lines of code, and every next idea is a small step: speed up over time (`on.every`), bad fruit (a second prefab with its own script), a high score (`best`, marked `save`).

---

## 7. Projects on disk

Plain, readable files that work well with git:

```
MyGame/
  project.lua          name, limits preset, palette, start scene
  data.lua             Game data
  behaviours/          your behaviours, in folders (Player/, Enemies/…)
  prefabs/             one file per prefab
  scenes/              one file per scene (map, objects, overrides)
  sprites/  tiles/     PNG plus a small .lua for frames, hitboxes, animations
  sounds/  music/
```

- Everything except images and audio is Lua tables or Lua code, readable and diffable.
- Every behaviour, prefab and scene has a stable id, so renaming never breaks references.

---

## 8. Export

- **Desktop**: Windows, macOS and Linux builds, plus a `.love` file.
- **Web**: a zip ready for itch.io (love.js).
- Exported games include only the engine, the project's files and the behaviours it uses. Editor-only features (the debugger, live editing) are left out.

---

## 9. Technology and rules

- **LÖVE 11.5**, LuaJIT; everything must also run in the web build (love.js): no threads, no blocking I/O in the main loop, no FFI-only features.
- The editor UI is drawn by LuNooka itself (immediate mode), at native resolution; only game art is pixel-scaled.
- One module per file; no new globals in engine or editor code.
- Game code runs in a sandbox: each behaviour gets its own environment containing the API, its settings and Game data.
- Limits always come from the project's limit preset; nothing is hard-coded.
- Automated tests run headless (`love src --test`) on every push.

---

## 10. Milestones

| # | Milestone | Ends with |
| --- | --- | --- |
| 0 | **Foundations** | App shell, UI toolkit, projects (new/open/save), tests, CI, builds |
| 1 | **The core** | Engine loop, objects, behaviours (sandboxed, settings, events), prefabs and overrides, Game data, scenes with tiles and collision, about ten built-in behaviours |
| 2 | **The live editor** | Scene page with live view, Inspector, layers, markers, edit/play states, a basic sprite editor with hitboxes, tile painting. **Fruit Drop can be made from start to finish.** |
| 3 | **Code you'll love** | Code page: editor with suggestions, name checking, chips, Insert menu, explain line, plain errors, recipes, debugger, hot reload |
| 4 | **Finish and share** | Menus, save/load, controllers, export (desktop and web), the full built-in behaviour library |
| 5 | **Make it beautiful** | Full sprite editor and animation, tilesets with auto-tiling, sound effects, music tracker, PICO-8 scenes |
| 6 | **Learn** | The guide, lessons and course, starter games for several genres |

Each milestone ends with something you can use, and Milestone 2 is the first big check: **can a first-timer make Fruit Drop?**

---

## 11. Open questions

- **Rewind**: how far back, and how much memory? (A few seconds of object state is cheap; the map is static.)
- **Physics**: simple box collisions and platformer movement cover most games. Should real physics (Box2D, which LÖVE includes) be an optional behaviour for physics games?
- **Multiplayer**: local multiplayer (several controllers) fits easily; online play is out of scope for now.
- **Mobile export**: possible with LÖVE, but later.
