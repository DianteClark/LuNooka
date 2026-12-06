-- The Play page: the game running live, with buttons to restart, pause and
-- step, a "Look inside" panel for any thing in the game, and the
-- messages the game prints. Code changes appear while it keeps running.
local ui = require("ui")
local rect = require("ui.rect")
local world = require("engine.world")
local palette = require("engine.palette")

local theme = ui.theme
local lg = love.graphics

local play = { id = "play", title = "Play", icon = "play" }

local serialize = require("util.serialize")
local files = require("util.files")

local SPEEDS = { 0.25, 0.5, 1, 2 }
local REWIND_KEEP = 300 -- snapshots, one every other frame: 10 seconds
local HEAT_CELL = 8
local SPEED_NAMES = { "Slower (¼)", "Slow (½)", "Normal", "Fast (2×)" }

-- Everything about the running game. Reset when another game opens.
local S = {}

local function reset()
  if S and S.world then S.world:pause_music() end
  S = {
    slug = nil, world = nil, canvas = nil,
    running = true, speed = 3, muted = false,
    acc = 0, stamp = nil, stamp_timer = 0,
    selected = nil, messages = {}, unread = 0, side_tab = 1,
    reload_error = nil, ever_focused = false,
    history = {}, rewind = nil,
  }
end
reset()
play.reset = reset

local function message(text, kind, from)
  local list = S.messages
  list[#list + 1] = { text = text, kind = kind or "print", from = from }
  if #list > 200 then table.remove(list, 1) end
  if S.side_tab ~= 2 then S.unread = S.unread + 1 end
end

-- --------------------------------------------------------------- the game ---

local function new_world(p)
  local w = world.new({
    sources = p:sources(),
    sprites = p:sprites(),
    maps = p:maps(),
    start_map = p:start_map(),
    sounds = p:sounds(),
    width = p.data.game.width,
    height = p.data.game.height,
    on_print = function(text, from) message(text, "print", from) end,
  })
  w.muted = S.muted
  return w
end

-- Makes sure the open project's game exists.
function play.ensure(app)
  local p = app.project
  if not p then
    if S.slug then reset() end
    return nil
  end
  if S.slug ~= p.slug or not S.world then
    if play.heat_slug ~= p.slug then play.load_heat(p) end
    reset()
    S.slug = p.slug
    S.world = new_world(p)
    S.stamp = p:code_stamp()
  end
  return S.world
end

function play.restart(app)
  local p = app.project
  if not p then return end
  if S.world then S.world:pause_music() end
  S.slug = nil
  play.ensure(app)
  S.running = true
  S.reload_error = nil
  S.selected = nil
end

function play.toggle_pause()
  if not S.world then return end
  S.running = not S.running
  if S.running then
    S.selected = nil
    -- Carrying on from a moment in the past: what came after is forgotten.
    if S.rewind then
      for i = #S.history, S.rewind + 1, -1 do S.history[i] = nil end
      S.rewind = nil
    end
  end
end

-- Goes back (or forward) through the last few seconds, while paused.
function play.rewind_to(i)
  local w = S.world
  if not w or #S.history == 0 then return end
  S.running = false
  i = math.max(1, math.min(#S.history, i))
  S.rewind = i
  w:restore(S.history[i])
  S.selected = nil
end

function play.step_back(n)
  if #S.history == 0 then return end
  play.rewind_to((S.rewind or #S.history) - (n or 1))
end

function play.step_forward(n)
  if not S.rewind then return end
  play.rewind_to(S.rewind + (n or 1))
end

-- --------------------------------------------------------------- heatmaps ---
-- Where the players went while you played (things that use "move" or
-- "platformer"), for each map. Kept in the project's playtest.lua.

play.heat = {}

function play.load_heat(p)
  play.heat_slug = p.slug
  play.heat = serialize.decode(files.read(require("core.project").path(p.slug, "playtest.lua")) or "") or {}
  play.heat_dirty, play.heat_timer = false, 0
end

function play.save_heat(app)
  if not (play.heat_dirty and app.project and play.heat_slug == app.project.slug) then return end
  files.write(require("core.project").path(app.project.slug, "playtest.lua"), serialize.encode(play.heat))
  play.heat_dirty = false
end

function play.heat_for(map_name) return play.heat[map_name] end

function play.clear_heat(app, map_name)
  play.heat[map_name] = nil
  play.heat_dirty = true
  play.save_heat(app)
end

local PLAYER_ABILITIES = { move = true, platformer = true }

local function record_heat(w)
  if not w.map_name or w.frame % 6 ~= 0 then return end
  local h = play.heat[w.map_name]
  if not h then
    h = { cell = HEAT_CELL, cells = {} }
    play.heat[w.map_name] = h
  end
  for _, o in ipairs(w.things) do
    for _, a in ipairs(o._abilities) do
      if PLAYER_ABILITIES[a.name] then
        local key = math.floor(o.x / h.cell) .. "," .. math.floor(o.y / h.cell)
        h.cells[key] = (h.cells[key] or 0) + 1
        play.heat_dirty = true
        break
      end
    end
  end
end

function play.step_once()
  if not S.world or S.world.error then return end
  S.running = false
  S.world:step()
end

function play.toggle_mute()
  S.muted = not S.muted
  if S.world then
    S.world.muted = S.muted
    if S.muted then S.world:pause_music() else S.world:resume_music() end
  end
end

-- The Sound page saved a sound: the game uses the new one from now on.
function play.sound_saved(app)
  if S.world and app.project then S.world.sounds = app.project:sounds() end
end

function play.is_running() return S.running end
function play.is_muted() return S.muted end

-- Sends a key to the game. Returns true if the game took it.
function play.keypressed(key)
  if not (S.world and play.focused) then return false end
  S.world.input:keypressed(key)
  return true
end

function play.keyreleased(key)
  if S.world then S.world.input:keyreleased(key) end
end

-- Notices code that changed on disk and swaps it into the running game.
local function check_code(app, dt)
  S.stamp_timer = S.stamp_timer + dt
  if S.stamp_timer < 0.4 then return end
  S.stamp_timer = 0
  local p = app.project
  local stamp = p:code_stamp()
  if stamp == S.stamp then return end
  S.stamp = stamp
  play.reload(app)
end

function play.reload(app)
  if not S.world then return end
  local ok, err = S.world:reload(app.project:sources())
  if ok then
    S.reload_error = nil
    message("Updated with your new code", "info")
  else
    S.reload_error = err
    if err then message(err.title .. (err.object and (" (" .. err.object .. ", line " .. tostring(err.line) .. ")") or ""), "error") end
  end
end

-- The Code page saved a file: swap it in straight away (or, with
-- quietly = true, just note that it's been seen).
function play.code_saved(app, quietly)
  if not app.project then return end
  play.ensure(app)
  S.stamp = app.project:code_stamp()
  if not quietly then play.reload(app) end
end

-- The Art page saved a sprite: the running game gets the new pictures.
function play.art_saved(app)
  if S.world and app.project then S.world:set_sprites(app.project:sprites()) end
end

-- The Map page saved a map: the one showing gets its new tiles at once.
-- (Placed objects show up the next time the map starts.)
function play.map_saved(app)
  if not (S.world and app.project) then return end
  local maps = app.project:maps()
  local w = S.world
  -- Moved, added or removed things only show when a map starts, so the
  -- game starts over the next time it's looked at.
  local function sig(d)
    local parts = {}
    for _, o in ipairs(d and d.objects or {}) do parts[#parts + 1] = o.name .. "@" .. o.x .. "," .. o.y end
    return table.concat(parts, ";")
  end
  local start = app.project:start_map()
  local watched = w.map_name or start
  if sig(w.maps[watched]) ~= sig(maps[watched]) or w.start_map ~= start then S.restart_when_seen = true end
  w:set_maps(maps, start)
end

play.CLIP_FRAMES = 160 -- 8 seconds

-- The last few seconds of play, as pictures (oldest first).
function play.clip()
  local out = {}
  for i, f in ipairs(S.clip or {}) do out[i] = f end
  return out
end

-- The game as it looks right now, as a picture.
function play.snapshot()
  return S.canvas and S.canvas:newImageData()
end

-- The mistake that stopped the game, if any: { title, text, object, line }.
function play.current_error()
  return S.world and S.world.error
end

function play.update(dt, app)
  local w = play.ensure(app)
  if not w then return end
  check_code(app, dt)
  -- The game only runs while it can be seen.
  local seen = app.page == "play" or S.view_seen
  if seen and S.restart_when_seen then
    S.restart_when_seen = false
    play.restart(app)
    w = S.world
  end
  S.view_seen = false
  if not seen or not S.running or w.error then
    -- Quiet while it can't be seen, or is paused.
    if not S.music_paused then w:pause_music() S.music_paused = true end
    if not seen then
      S.acc = 0
      return
    end
  elseif S.music_paused then
    S.music_paused = false
    w:resume_music()
  end
  if S.running and not w.error then
    S.acc = math.min(S.acc + dt * SPEEDS[S.speed], world.STEP * 5)
    while S.acc >= world.STEP do
      S.acc = S.acc - world.STEP
      w:step()
      if w.error then break end
      -- Remember the moment, for rewinding (every other frame).
      if w.frame % 2 == 0 then
        S.history[#S.history + 1] = w:snapshot()
        if #S.history > REWIND_KEEP then table.remove(S.history, 1) end
      end
      record_heat(w)
    end
  end
  play.heat_timer = (play.heat_timer or 0) + dt
  if play.heat_timer > 5 then
    play.heat_timer = 0
    play.save_heat(app)
  end
  if w.error and not S.error_logged then
    S.error_logged = true
    message(w.error.title .. (w.error.object and (" (" .. w.error.object .. ", line " .. tostring(w.error.line) .. ")") or ""), "error")
  elseif not w.error then
    S.error_logged = false
  end
end

-- ---------------------------------------------------------------- drawing ---

local function fmt(v)
  local t = type(v)
  if t == "number" then
    if v == math.floor(v) and math.abs(v) < 1e9 then return tostring(v) end
    return string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")
  elseif t == "string" then return "\"" .. v .. "\""
  elseif world.is_thing(v) then return tostring(v)
  elseif t == "table" then
    local n = 0
    for _ in pairs(v) do n = n + 1 end
    return "a list (" .. n .. ")"
  end
  return tostring(v)
end

local function toolbar(r, app)
  local c, m = theme.colors, theme.m
  local z = theme.zoom
  local w = S.world
  local x = r
  local function btn(width) return rect.cut_left(x, width * z), rect.cut_left(x, 6) end
  local b = btn(108)
  if ui.button("Restart", { rect = b, icon = "restart", id = "play:restart", tooltip = "Start the game again (F5)" }) then
    play.restart(app)
  end
  b = btn(108)
  if S.running then
    if ui.button("Pause", { rect = b, icon = "pause", id = "play:pause", tooltip = "Pause, then click things to look inside (F6)",
      disabled = w and w.error ~= nil }) then
      play.toggle_pause()
    end
  else
    if ui.button("Resume", { rect = b, icon = "play", id = "play:pause", variant = "primary", color = c.coral,
      tooltip = "Carry on (F6)", disabled = w and w.error ~= nil }) then
      play.toggle_pause()
    end
  end
  b = btn(m.row)
  if ui.icon_button("step", { rect = b, id = "play:step", framed = true, tooltip = "Go forward one frame (F7)",
    disabled = w and w.error ~= nil }) then
    play.step_once()
  end
  rect.cut_left(x, 6)
  b = btn(140)
  local sp, changed = ui.dropdown("play:speed", S.speed, SPEED_NAMES, { rect = b })
  if changed then S.speed = sp end
  b = btn(m.row)
  if ui.icon_button(S.muted and "mute" or "volume", { rect = b, id = "play:mute", framed = true,
    tooltip = S.muted and "Sound is off" or "Sound is on" }) then
    play.toggle_mute()
  end
  if w then
    local n = #w.things
    local secs = math.floor(w.time)
    local info = string.format("%d %s  ·  %d:%02d", n, n == 1 and "thing" or "things", math.floor(secs / 60), secs % 60)
    ui.draw_text(info, x, theme.fonts.small, c.text_faint, "right")
  end
end

-- Where the game is drawn, and how big.
local function view_rect(r, w)
  local s = math.min(r.w / w.width, r.h / w.height)
  if s >= 1 then s = math.floor(s) end
  local vw, vh = math.floor(w.width * s), math.floor(w.height * s)
  return rect.new(math.floor(r.x + (r.w - vw) / 2), math.floor(r.y + (r.h - vh) / 2), vw, vh), s
end

local function outline(vr, s, w, o, color, width)
  local x = vr.x + (o.x - o.w / 2 - w.camera.x) * s
  local y = vr.y + (o.y - o.h / 2 - w.camera.y) * s
  lg.setLineWidth(width or 2)
  lg.setColor(color)
  lg.rectangle("line", math.floor(x) - 2, math.floor(y) - 2, math.max(4, o.w * s) + 4, math.max(4, o.h * s) + 4, 3, 3)
  lg.setLineWidth(1)
end

local function error_card(area, err, app)
  local c, m = theme.colors, theme.m
  local body = theme.fonts.body
  local width = math.min(area.w - 24, 520 * theme.zoom)
  local compact = width < 420 * theme.zoom
  local inner_w = width - m.pad * 4
  local _, lines = body:getWrap(err.text or "", inner_w)
  local _, title_lines = theme.fonts.heading:getWrap(err.title or "", inner_w - 26)
  local th = #title_lines * (theme.fonts.heading:getHeight() + 2)
  local h = m.pad * 2 + th + 8 + body:getHeight() + 10
    + (err.code and (theme.fonts.mono:getHeight() + 18) or 0)
    + #lines * body:getHeight() * 1.25 + 14 + m.row + m.pad
  local card = rect.center(area, width, math.min(area.h - 16, h))
  ui.draw_shadow(card, m.radius + 4)
  ui.draw_rect(card, c.panel, m.radius + 4)
  ui.draw_rect(card, theme.alpha(c.danger, 0.55), m.radius + 4, "line", 1.5)
  ui.block(card, "play:error-card")
  ui.push_clip(card)
  ui.begin_layout(rect.inset(card, m.pad * 2, m.pad), { gap = 6 })
  local head = ui.next(th + 4)
  ui.icon("bug", head.x + 9, head.y + theme.fonts.heading:getHeight() / 2 + 2, 18, c.danger)
  for i, tl in ipairs(title_lines) do
    ui.draw_text(tl, rect.new(head.x + 26, head.y + (i - 1) * (theme.fonts.heading:getHeight() + 2), head.w - 26,
      theme.fonts.heading:getHeight() + 4), theme.fonts.heading, c.text, "left")
  end
  if err.object then
    ui.label("In " .. err.object .. (err.line and (", line " .. err.line) or ""),
      { font = body, color = theme.page_color("code") })
  end
  if err.code then
    local cr = ui.next(theme.fonts.mono:getHeight() + 12)
    ui.draw_rect(cr, c.surface, m.radius - 2)
    local code = err.code:gsub("\t", "  "):gsub("^%s+", "")
    ui.draw_text((err.line and (err.line .. "  ") or "") .. code, cr, theme.fonts.mono, c.text, "left", 10)
  end
  ui.paragraph(err.text or "", { color = c.text_muted })
  ui.space(4)
  local row = compact and ui.row({ 1, 1 }) or ui.row({ 1, "130", "120" })
  if compact then row = { nil, row[1], row[2] } end
  if err.object and app.project and ui.button("Show me", { rect = row[2], icon = "code", id = "play:open-file",
    tooltip = "Opens " .. err.object .. " on the Code page, at this line" }) then
    require("app.pages.code").open(app, err.object, err.line)
  end
  if ui.button("Restart", { rect = row[3], icon = "restart", variant = "primary", color = c.coral, id = "play:err-restart" }) then
    play.restart(app)
  end
  if row[1] and ui.button("Copy", { rect = row[1], variant = "ghost", id = "play:copy", align = "left",
    tooltip = "Copy the details, to ask for help" }) then
    love.system.setClipboardText((err.object or "?") .. ", line " .. tostring(err.line) .. ": " .. tostring(err.raw))
    app.toast("Copied", "info")
  end
  ui.end_layout()
  ui.pop_clip()
end

local GAME_ID = "play:game"

local function game_view(r, app)
  local c, m = theme.colors, theme.m
  local w = S.world
  ui.draw_rect(r, theme.mix(c.window, c.panel, 0.4), m.radius)
  if not w then return end
  local vr, s = view_rect(rect.inset(r, m.pad), w)

  -- Draw the game into its own small picture, then scale it up crisply.
  if not S.canvas or S.canvas:getWidth() ~= w.width or S.canvas:getHeight() ~= w.height then
    S.canvas = lg.newCanvas(w.width, w.height)
    S.canvas:setFilter("nearest", "nearest")
  end
  lg.push("all")
  lg.origin()
  lg.setScissor()
  lg.setCanvas(S.canvas)
  w:draw()
  lg.pop()
  -- Keep the last few seconds, for GIFs (20 pictures a second).
  if S.running and not w.error and w.frame ~= S.last_capture then
    S.capture_tick = (S.capture_tick or 0) + 1
    if S.capture_tick % 3 == 0 then
      S.clip = S.clip or {}
      S.clip[#S.clip + 1] = S.canvas:newImageData()
      if #S.clip > play.CLIP_FRAMES then table.remove(S.clip, 1) end
    end
    S.last_capture = w.frame
  end
  ui.draw_shadow(vr, 2)
  lg.setColor(1, 1, 1, 1)
  lg.draw(S.canvas, vr.x, vr.y, 0, s, s)

  local hovered, pressed = ui.interact(ui.id(GAME_ID), vr)
  local gid = ui.id(GAME_ID)
  local mx, my = love.mouse.getPosition()
  local gx, gy = (mx - vr.x) / s, (my - vr.y) / s
  w.mouse_x, w.mouse_y = gx, gy
  local paused = not S.running or w.error

  if pressed then
    if paused and not w.error then
      S.selected = w:thing_at(gx, gy) or S.selected
      S.side_tab = 1
    elseif not paused then
      ui.set_focus(gid)
      S.ever_focused = true
    end
  end
  local focused = ui.focus == gid
  if focused then ui.keep_focus(gid) end
  if focused ~= play.focused then
    play.focused = focused
    if not focused then w.input:release_all() end
  end
  w.input.mouse_held = focused and ui.input.down[1] == true and hovered or false

  ui.push_clip(r)
  -- Highlights for looking inside.
  if paused and not w.error and hovered then
    local o = w:thing_at(gx, gy)
    if o and o ~= S.selected then outline(vr, s, w, o, theme.alpha(c.text, 0.5), 1.5) end
    ui.set_cursor(o and "hand" or nil)
  end
  if S.selected and not S.selected._dead and S.selected.name ~= world.GAME then
    outline(vr, s, w, S.selected, c.sunflower, 2)
  end
  if focused then
    ui.draw_rect(rect.inset(vr, -3), theme.alpha(theme.page_color("play"), 0.9), 4, "line", 2)
  end

  -- Little hints along the bottom.
  local hint
  if w.error then hint = nil
  elseif paused and #S.history > 1 then
    -- The rewind bar: drag back through the last few seconds.
    hint = nil
    local f = theme.fonts.small
    local bw = math.min(r.w - m.pad * 4, 520 * theme.zoom)
    local br = rect.new(math.floor(r.x + (r.w - bw) / 2), r.y + r.h - m.pad - 30 * theme.zoom, bw, 26 * theme.zoom)
    ui.draw_rect(rect.inset(br, -6), theme.alpha(c.window, 0.9), (br.h + 12) / 2)
    local label_w = 128 * theme.zoom
    local track = rect.new(br.x + 8, br.y + br.h / 2 - 3, br.w - label_w - 16, 6)
    ui.draw_rect(track, c.surface_active, 3)
    local n = #S.history
    local at = S.rewind or n
    local t = (at - 1) / math.max(1, n - 1)
    ui.draw_rect(rect.new(track.x, track.y, track.w * t, track.h), theme.page_color("play"), 3)
    lg.setColor(c.text)
    lg.circle("fill", track.x + track.w * t, track.y + 3, 7, 20)
    local back = (n - at) * 2 * world.STEP
    ui.draw_text(back < 0.05 and "Now" or string.format("%.1f s ago", back), rect.new(track.x + track.w + 8, br.y, label_w, br.h),
      f, c.text_muted, "left")
    local _, _, _, held = ui.interact(ui.id("play:rewind"), rect.new(track.x - 8, br.y, track.w + 16, br.h))
    if held then
      local k = math.max(0, math.min(1, (ui.input.mx - track.x) / track.w))
      local i = math.floor(1 + k * (n - 1) + 0.5)
      if i ~= S.rewind then play.rewind_to(i) end
    end
    ui.tooltip("Drag back in time, change the code if you like, then carry on from there. [ and ] step too.")
  elseif paused then hint = "Paused. Click anything in the game to look inside."
  elseif not focused then hint = S.ever_focused and "Click the game to play again" or "Click the game to play  ·  Esc lets go"
  end
  if hint then
    local f = theme.fonts.small
    local hw = f:getWidth(hint) + m.pad * 2
    local hr = rect.new(math.floor(r.x + (r.w - hw) / 2), r.y + r.h - m.pad - 26 * theme.zoom, hw, 24 * theme.zoom)
    ui.draw_rect(hr, theme.alpha(c.window, 0.88), hr.h / 2)
    ui.draw_text(hint, hr, f, c.text_muted, "center")
  end

  -- A change with a typing mistake: the game carries on with the old code.
  if S.reload_error and not w.error then
    local e = S.reload_error
    local text = "Not updated: " .. e.title .. (e.object and ("  (" .. e.object .. ", line " .. tostring(e.line) .. ")") or "")
    local f = theme.fonts.small
    local br = rect.new(r.x + m.pad, r.y + m.pad, math.min(r.w - m.pad * 2, f:getWidth(text) + 40), 26 * theme.zoom)
    ui.draw_rect(br, theme.alpha(c.warning, 0.92), m.radius - 2)
    ui.icon("bug", br.x + 14, br.y + br.h / 2, 14, c.on_accent)
    ui.draw_text(text, rect.new(br.x + 26, br.y, br.w - 30, br.h), f, c.on_accent, "left")
    ui.interact(ui.id("play:reload-err"), br)
    ui.tooltip(e.text .. "  The game keeps running your last working code until it's fixed.")
  end
  ui.pop_clip()

  if w.error then error_card(r, w.error, app) end
end

-- ------------------------------------------------------------ side panel ---

local function inspector(r, app)
  local c, m = theme.colors, theme.m
  local w = S.world
  if not w then return end
  ui.begin_layout(r, { gap = 6 })
  -- Every kind of thing in the game, with how many there are.
  local counts, names = {}, {}
  for _, o in ipairs(w.things) do
    if not counts[o.name] then counts[o.name] = 0 names[#names + 1] = o.name end
    counts[o.name] = counts[o.name] + 1
  end
  local chips = { world.GAME }
  for _, n in ipairs(names) do chips[#chips + 1] = n end
  local f = theme.fonts.small
  local x, row = r.x, ui.next(26 * theme.zoom)
  for _, name in ipairs(chips) do
    local label = name .. (counts[name] and counts[name] > 1 and (" ×" .. counts[name]) or "")
    local cw = f:getWidth(label) + 20
    if x + cw > r.x + r.w then
      row = ui.next(26 * theme.zoom)
      x = r.x
    end
    local cr = rect.new(x, row.y, cw, row.h)
    local sel = S.selected and S.selected.name == name
    local hovered, _, clicked = ui.interact(ui.id("chip:" .. name), cr)
    ui.draw_rect(cr, sel and theme.alpha(c.sunflower, 0.25) or (hovered and c.surface_hover or c.surface), cr.h / 2)
    ui.draw_text(label, cr, f, sel and c.text or c.text_muted, "center")
    if hovered then ui.set_cursor("hand") end
    if clicked then
      if name == world.GAME then S.selected = w.game
      else
        -- Clicking again steps through each copy.
        local list = w.api.all(name)
        local idx = 1
        for i, o in ipairs(list) do if o == S.selected then idx = i % #list + 1 end end
        S.selected = list[idx]
      end
    end
    x = x + cw + 6
  end
  ui.space(4)

  local o = S.selected
  if not o then
    ui.paragraph("Pause the game and click on something to see its values. Or pick one above.",
      { color = c.text_faint, font = theme.fonts.body })
    ui.end_layout()
    return
  end
  local head = ui.next(theme.fonts.heading:getHeight() + 6)
  local col = palette.resolve(o.color) or palette.colors.white
  if o.name ~= world.GAME then
    lg.setColor(col)
    lg.rectangle("fill", head.x, head.y + head.h / 2 - 6, 12, 12, 3, 3)
  end
  local tx = o.name ~= world.GAME and 20 or 0
  ui.draw_text(o.name ~= world.GAME and tostring(o) or "Game", rect.new(head.x + tx, head.y, head.w - tx, head.h),
    theme.fonts.heading, c.text, "left")
  if o._dead then
    ui.draw_text("gone", head, f, c.text_faint, "right")
  elseif ui.button("Code", { rect = rect.new(head.x + head.w - 72 * theme.zoom, head.y, 72 * theme.zoom, head.h),
    icon = "code", variant = "ghost", id = "play:goto-code", tooltip = "See " .. o.name .. "'s code" }) then
    require("app.pages.code").open(app, o.name)
  end
  if #o._abilities > 0 then
    local list = {}
    for _, a in ipairs(o._abilities) do list[#list + 1] = a.name end
    ui.label("Uses " .. table.concat(list, ", "), { font = f, color = theme.page_color("code") })
  end
  ui.space(2)

  -- Its values: the usual ones first, then its own. Drag a number to change it.
  local keys, seen = {}, {}
  local skip = { name = true, id = true, hit_wall = true, hit_floor = true, hit_ceiling = true }
  if o.name ~= world.GAME then
    for _, k in ipairs(world.FIELDS) do keys[#keys + 1] = k seen[k] = true end
  else
    for _, k in ipairs({ "width", "height", "background" }) do keys[#keys + 1] = k seen[k] = true end
    skip.x, skip.y, skip.w, skip.h, skip.vx, skip.vy, skip.color, skip.shape, skip.solid, skip.ghost,
      skip.visible, skip.layer, skip.angle, skip.scale, skip.alpha, skip.flip, skip.on_floor, skip.on_wall,
      skip.on_ceiling = true, true, true, true, true, true, true, true, true, true, true, true, true, true,
      true, true, true, true, true
  end
  local own = {}
  for k, v in pairs(o) do
    if type(k) == "string" and k:sub(1, 1) ~= "_" and not seen[k] and not skip[k] and type(v) ~= "function" then
      own[#own + 1] = k
    end
  end
  table.sort(own)

  local area = ui.next(r.y + r.h - ui.current_layout().y)
  ui.end_layout()
  ui.begin_scroll("inspect", area, { gap = 0 })
  local mono = theme.fonts.mono_small
  local rh = math.floor(22 * theme.zoom)
  local function value_row(k, own_value)
    local v = o[k]
    local vr = ui.next(rh)
    local id = ui.id("val:" .. k)
    local hovered, pressed, clicked, held = ui.interact(id, vr)
    if hovered then ui.draw_rect(vr, c.surface_hover, 4) end
    local half = math.floor(vr.w * 0.45)
    ui.draw_text(k, rect.new(vr.x, vr.y, half, vr.h), mono, own_value and c.text or c.text_muted, "left", 6)
    local vcol = c.text
    if type(v) == "number" then vcol = c.peach
    elseif type(v) == "string" then vcol = c.mint
    elseif type(v) == "boolean" then vcol = c.sky end
    ui.draw_text(fmt(v), rect.new(vr.x + half, vr.y, vr.w - half, vr.h), mono, vcol, "left", 6)
    if type(v) == "number" and not o._dead then
      if hovered or held then ui.set_cursor("sizewe") end
      local st = ui.state(id, { start = 0 })
      if pressed then st.start = v end
      if held then
        local dx = ui.input.mx - ui.input.press_x
        local int = st.start == math.floor(st.start)
        local step = int and 1 or 0.1
        local nv = st.start + math.floor(dx / 3) * step
        if not int then nv = math.floor(nv * 10 + 0.5) / 10 end
        o[k] = nv
      end
      if hovered and not held then ui.tooltip("Drag left or right to change it") end
    elseif type(v) == "boolean" and not o._dead and hovered then
      ui.set_cursor("hand")
      ui.tooltip("Click to switch it")
    end
    if type(v) == "boolean" and not o._dead and clicked then
      o[k] = not v
    end
  end
  for _, k in ipairs(keys) do value_row(k, false) end
  if #own > 0 then
    ui.space(6)
    ui.label("Its own values", { font = f, color = c.text_faint })
    for _, k in ipairs(own) do value_row(k, true) end
  end
  ui.end_scroll()
end

-- ------------------------------------------------------------------ tests ---

function play.run_tests(app)
  local p = app.project
  if not p then return end
  require("app.pages.code").save_all(app)
  local tests = p:tests_source()
  if not tests then
    S.tests = { missing = true }
    S.side_tab = 3
    return
  end
  local results, err = require("engine.checks").run({ sources = p:sources(), tests = tests, sprites = p:sprites(),
    maps = p:maps(), sounds = p:sounds(), start_map = p:start_map(), width = p.data.game.width, height = p.data.game.height })
  S.tests = { results = results, error = err, when = os.time() }
  S.side_tab = 3
  local failed = 0
  for _, r in ipairs(results or {}) do if not r.ok then failed = failed + 1 end end
  if err then app.toast("The Tests file has a mistake", "danger")
  elseif failed == 0 then app.toast("All " .. #results .. " tests passed!", "success")
  else app.toast(failed .. " of " .. #results .. " tests failed", "warning") end
end

local function tests_panel(r, app)
  local c, m = theme.colors, theme.m
  local t = S.tests
  ui.begin_layout(r, { gap = 6 })
  if ui.button("Run the tests", { icon = "check", variant = "primary", color = c.mint, id = "tests:run",
    tooltip = "Each test plays a fresh copy of the game, very fast (F8)" }) then play.run_tests(app) end
  if not app.project:tests_source() then
    ui.paragraph("Tests are little checks that your game works, so changes don't break it. They live in a Tests file.",
      { color = c.text_muted })
    if ui.button("Make a Tests file", { icon = "plus", id = "tests:make" }) then
      app.project:add_object("Tests", require("engine.checks").STARTER)
      require("app.pages.code").open(app, "Tests")
    end
    ui.end_layout()
    return
  end
  if not t then
    ui.paragraph("Press Run to check your game.", { color = c.text_faint })
  elseif t.error then
    ui.label("The Tests file has a mistake", { color = c.danger })
    ui.paragraph(t.error.title .. ". " .. (t.error.text or ""), { color = c.text_muted, font = theme.fonts.small })
    if ui.button("Show me", { icon = "code", id = "tests:err" }) then require("app.pages.code").open(app, "Tests", t.error.line) end
  elseif t.results then
    local passed = 0
    for _, res in ipairs(t.results) do if res.ok then passed = passed + 1 end end
    ui.label(passed .. " of " .. #t.results .. " passed", { font = theme.fonts.label,
      color = passed == #t.results and c.success or c.warning })
    for i, res in ipairs(t.results) do
      local f = theme.fonts.small
      local _, lines = f:getWrap(res.message or "", r.w - 30)
      local row = ui.next(f:getHeight() * (1 + (res.ok and 0 or #lines)) + 12)
      local hovered, _, clicked = ui.interact(ui.id("test:" .. i), row)
      if hovered then ui.draw_rect(row, c.surface_hover, 4) ui.set_cursor("hand") ui.tooltip("Show this test in the code") end
      ui.icon(res.ok and "check" or "close", row.x + 10, row.y + 6 + f:getHeight() / 2, 12, res.ok and c.success or c.danger)
      ui.draw_text(res.name, rect.new(row.x + 24, row.y + 4, row.w - 28, f:getHeight() + 2), theme.fonts.body, c.text, "left")
      if not res.ok then
        lg.setFont(f)
        lg.setColor(c.text_muted)
        for k, line in ipairs(lines) do lg.print(line, row.x + 24, row.y + 6 + k * f:getHeight()) end
      end
      if clicked then
        local where = (not res.ok and res.object and res.object ~= "Tests") and res.object or "Tests"
        require("app.pages.code").open(app, where, res.line)
      end
    end
  end
  ui.end_layout()
end

local function messages_panel(r)
  local c, m = theme.colors, theme.m
  if #S.messages == 0 then
    ui.begin_layout(r)
    ui.paragraph("Anything your game prints shows up here. Try print(\"hello\") in create().",
      { color = c.text_faint })
    ui.end_layout()
    return
  end
  local bottom = rect.cut_bottom(r, m.row)
  rect.cut_bottom(r, 4)
  ui.begin_scroll("messages", r, { gap = 2 })
  local mono = theme.fonts.mono_small
  for _, msg in ipairs(S.messages) do
    local text = (msg.from and (msg.from .. ": ") or "") .. msg.text
    local _, lines = mono:getWrap(text, ui.current_layout().r.w - 12)
    local mr = ui.next(#lines * mono:getHeight() + 6)
    local col = msg.kind == "error" and c.danger or (msg.kind == "info" and c.text_faint or c.text)
    lg.setFont(mono)
    lg.setColor(col)
    lg.printf(text, mr.x + 6, mr.y + 3, mr.w - 12)
  end
  ui.end_scroll()
  if S.scroll_down then
    ui.scroll_to("messages", 1e9)
    S.scroll_down = false
  end
  if ui.button("Clear", { rect = rect.cut_right(bottom, 80 * theme.zoom), variant = "ghost", id = "play:clear" }) then
    S.messages = {}
  end
end

local function side_panel(r, app)
  local c, m = theme.colors, theme.m
  ui.draw_rect(r, c.panel_header, m.radius)
  local inner = rect.inset(r, m.pad)
  local tabs = rect.cut_top(inner, m.row)
  rect.cut_top(inner, m.gap)
  local labels = { "Look inside", "Messages" .. (S.unread > 0 and (" (" .. S.unread .. ")") or ""), "Tests" }
  local sel, changed = ui.tabs("play:side", labels, S.side_tab, { rect = tabs, color = theme.page_color("play") })
  if changed then
    S.side_tab = sel
    if sel == 2 then S.unread, S.scroll_down = 0, true end
  end
  ui.push_clip(inner)
  if S.side_tab == 1 then inspector(inner, app)
  elseif S.side_tab == 2 then messages_panel(inner)
  else tests_panel(inner, app) end
  ui.pop_clip()
end

-- A smaller view of the running game, for beside the code.
function play.draw_view(r, app)
  local w = play.ensure(app)
  if not w then return end
  S.view_seen = true
  local m, c = theme.m, theme.colors
  local inner = rect.copy(r)
  local bar = rect.cut_top(inner, m.row)
  rect.cut_top(inner, m.gap)
  local b = rect.cut_left(bar, m.row)
  if ui.icon_button("restart", { rect = b, id = "view:restart", framed = true, tooltip = "Restart (F5)" }) then
    play.restart(app)
  end
  rect.cut_left(bar, 4)
  b = rect.cut_left(bar, m.row)
  if ui.icon_button(S.running and "pause" or "play", { rect = b, id = "view:pause", framed = true,
    tooltip = S.running and "Pause (F6)" or "Resume (F6)", disabled = w.error ~= nil }) then
    play.toggle_pause()
  end
  rect.cut_left(bar, 4)
  b = rect.cut_left(bar, m.row)
  if ui.icon_button(S.muted and "mute" or "volume", { rect = b, id = "view:mute", framed = true,
    tooltip = S.muted and "Sound is off" or "Sound is on" }) then
    play.toggle_mute()
  end
  local open = rect.cut_right(bar, 92 * theme.zoom)
  if ui.button("Bigger", { rect = open, icon = "external", id = "view:open", variant = "ghost",
    tooltip = "Open the Play page, with Look inside and Messages" }) then
    app.go("play")
  end
  local n = #w.things
  ui.draw_text(n .. (n == 1 and " thing" or " things"), bar, theme.fonts.small, c.text_faint, "center")
  game_view(inner, app)
end

function play.draw(r, app)
  local w = play.ensure(app)
  local m = theme.m
  if not w then return end
  local inner = rect.inset(r, m.pad)
  local bar = rect.cut_top(inner, m.row)
  rect.cut_top(inner, m.gap)
  local side_w = math.floor(math.min(320 * theme.zoom, inner.w * 0.34))
  local side
  if inner.w > 640 then
    side = rect.cut_right(inner, side_w)
    rect.cut_right(inner, m.gap)
  end
  toolbar(bar, app)
  game_view(inner, app)
  if side then side_panel(side, app) end
end

return play
