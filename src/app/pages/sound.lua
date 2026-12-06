-- The Sound page: sound effects from a few dials, and songs from notes.
--
--   left:   the game's sounds and songs
--   middle: for a sound, one-click starting points and its dials;
--           for a song, a piano roll with four tracks
--
-- Sounds save themselves, and the game uses the new ones straight away.
local ui = require("ui")
local rect = require("ui.rect")
local synth = require("engine.synth")
local sfx = require("engine.sfx")
local project_mod = require("core.project")

local theme = ui.theme
local lg = love.graphics

local snd = { id = "sound", title = "Sound", icon = "sound" }

local SAVE_DELAY = 0.5
local LOW, HIGH = 36, 84 -- the notes the piano roll shows (C2 to C6)

local PRESET_NAMES = { coin = "Coin", jump = "Jump", hit = "Hit", shoot = "Shoot", explode = "Explosion",
  powerup = "Power-up", blip = "Blip", lose = "Lose", random = "Surprise me" }
local WAVE_NAMES = { "Square", "Triangle", "Saw", "Sine", "Noise" }
local PARAM_NAMES = { pitch = "Starts at", pitch_end = "Ends at", length = "Length", attack = "Fade in",
  fade = "Fade out", vibrato = "Wobble", vibrato_speed = "Wobble speed", volume = "Volume" }

local S

local function reset()
  S = {
    slug = nil, names = {}, current = nil, sounds = {}, pending = {},
    track = 1, scroll = nil, wave_cache = {}, dialog = nil, play_on_release = false,
    drag = nil, playing = false,
  }
end
reset()

local function refresh(app) S.names = app.project:sound_names() end

function snd.ensure(app)
  local p = app.project
  if not p then
    if S.slug then sfx.stop_music() reset() end
    return false
  end
  if S.slug ~= p.slug then
    reset()
    S.slug = p.slug
    refresh(app)
    S.current = S.names[1]
  end
  return true
end

local function sound_of(app, name)
  name = name or S.current
  if not name then return nil end
  if not S.sounds[name] then
    local s = app.project:read_sound(name)
    if not s then return nil end
    S.sounds[name] = s
  end
  return S.sounds[name]
end

function snd.open(app, name)
  if not snd.ensure(app) then return end
  if S.playing then sfx.stop_music() S.playing = false end
  S.current, S.scroll = name, nil
  app.go("sound")
end

local function changed(name) S.pending[name] = 0 end

local function save_now(app, name)
  local s = S.sounds[name]
  if not s then return end
  local ok, err = app.project:write_sound(name, s)
  if ok then S.pending[name] = nil else app.toast("Couldn't save " .. name .. ": " .. tostring(err), "danger") end
  return ok
end

function snd.save_all(app)
  local any = false
  for name in pairs(S.pending) do if save_now(app, name) then any = true end end
  if any then require("app.pages.play").sound_saved(app) end
end

function snd.update(dt, app)
  if not snd.ensure(app) then return end
  local saved = false
  for name, t in pairs(S.pending) do
    t = t + dt
    S.pending[name] = t
    if t >= SAVE_DELAY and not S.drag then
      if save_now(app, name) then saved = true end
    end
  end
  if saved then require("app.pages.play").sound_saved(app) end
  -- The song stops when you go to another page.
  if app.page ~= "sound" and S.playing then sfx.stop_music() S.playing = false end
end

-- Plays the sound (or starts and stops the song).
function snd.play(app)
  local s = sound_of(app)
  if not s then return end
  if s.kind == "effect" then
    sfx.play_params(s.params)
  elseif S.playing then
    sfx.stop_music()
    S.playing = false
  else
    S.playing = sfx.music(s.song, 0.8)
  end
end

local function draw_wave_icon(kind, r, color)
  lg.setColor(color)
  lg.setLineWidth(1.5)
  local pts = {}
  local n = 24
  for i = 0, n do
    local t = i / n
    local v
    if kind == "square" then v = (t * 2) % 1 < 0.5 and 1 or -1
    elseif kind == "triangle" then v = 1 - 4 * math.abs(((t * 2) % 1) - 0.5)
    elseif kind == "saw" then v = 2 * ((t * 2) % 1) - 1
    elseif kind == "sine" then v = math.sin(t * math.pi * 4)
    else v = math.sin(i * 12.9898) * 0.9 end
    pts[#pts + 1] = r.x + t * r.w
    pts[#pts + 1] = r.y + r.h / 2 - v * r.h * 0.4
  end
  lg.line(pts)
  lg.setLineWidth(1)
end

-- ----------------------------------------------------------- effect page ---

local function waveform(r, p)
  local c = theme.colors
  ui.draw_rect(r, theme.mix(c.window, c.panel, 0.4), theme.m.radius)
  local key = table.concat({ p.wave, p.pitch, p.pitch_end, p.length, p.attack, p.fade, p.vibrato, p.vibrato_speed, p.volume,
    p.arp and table.concat(p.arp, ",") or "" }, "|")
  local cache = S.wave_cache
  if cache.key ~= key or cache.w ~= r.w then
    local buf, n = synth.render_effect(p)
    local cols = math.floor(r.w - 16)
    local mins, maxs = {}, {}
    for x = 1, cols do
      local a, b = math.floor((x - 1) / cols * n) + 1, math.floor(x / cols * n)
      local lo, hi = 0, 0
      for i = a, math.max(a, b), math.max(1, math.floor((b - a) / 40)) do
        local v = buf[i] or 0
        if v < lo then lo = v end
        if v > hi then hi = v end
      end
      mins[x], maxs[x] = lo, hi
    end
    cache.key, cache.w, cache.mins, cache.maxs, cache.cols = key, r.w, mins, maxs, cols
  end
  local mid = r.y + r.h / 2
  lg.setColor(theme.alpha(c.sunflower, 0.85))
  for x = 1, cache.cols do
    local y1, y2 = mid - cache.maxs[x] * r.h * 0.45, mid - cache.mins[x] * r.h * 0.45
    lg.rectangle("fill", r.x + 8 + x - 1, y1, 1, math.max(1, y2 - y1))
  end
  ui.draw_text(string.format("%.2fs", p.length), rect.new(r.x, r.y + r.h - 20, r.w - 8, 18), theme.fonts.small, c.text_faint, "right")
end

local function effect_page(r, app, s, name)
  local c, m = theme.colors, theme.m
  local p = s.params
  ui.begin_layout(r, { gap = 10 })
  local head = ui.next(m.row + 8)
  ui.icon("volume", head.x + 12, head.y + head.h / 2, 18, theme.page_color("sound"))
  ui.draw_text(name, rect.new(head.x + 30, head.y, head.w, head.h), theme.fonts.title, c.text, "left")
  local pb = rect.new(head.x + head.w - 130 * theme.zoom, head.y, 130 * theme.zoom, head.h)
  if ui.button("Play", { rect = pb, icon = "play", variant = "primary", color = theme.page_color("sound"), id = "snd:play",
    tooltip = "Hear it (Space)" }) then snd.play(app) end
  local use = "play(\"" .. name .. "\")"
  local ur = rect.new(pb.x - 200 * theme.zoom - 8, head.y, 200 * theme.zoom, head.h)
  if ui.button(use, { rect = ur, variant = "ghost", id = "snd:copy", font = theme.fonts.mono_small,
    tooltip = "Copy this, to use the sound in code" }) then
    love.system.setClipboardText(use)
    app.toast("Copied " .. use, "success")
  end

  -- One click for a whole new sound of a kind.
  ui.label("Start from", { font = theme.fonts.label, color = c.text_muted })
  local per_row = math.max(3, math.floor(r.w / (120 * theme.zoom)))
  local i = 0
  local row
  for _, kind in ipairs(synth.PRESETS) do
    if i % per_row == 0 then row = ui.row((function() local w = {} for k = 1, per_row do w[k] = 1 end return w end)()) end
    i = i + 1
    if ui.button(PRESET_NAMES[kind], { rect = row[(i - 1) % per_row + 1], id = "pre:" .. kind,
      icon = kind == "random" and "sparkle" or nil,
      tooltip = "A new " .. PRESET_NAMES[kind]:lower() .. " sound. Click again for a different one." }) then
      local fresh = synth.effect(synth.preset(kind, love.math.random))
      fresh.volume = p.volume
      s.params = fresh
      changed(name)
      sfx.play_params(fresh)
    end
  end

  -- The wave: the sound's basic character.
  ui.label("Sound", { font = theme.fonts.label, color = c.text_muted })
  local wr = ui.row({ 1, 1, 1, 1, 1 }, math.floor(48 * theme.zoom))
  for k, wave in ipairs(synth.WAVES) do
    local b = wr[k]
    local hovered, _, clicked = ui.interact(ui.id("wave:" .. wave), b)
    local on = p.wave == wave
    ui.draw_rect(b, on and theme.alpha(theme.page_color("sound"), 0.25) or (hovered and c.surface_hover or c.surface), m.radius)
    if on then ui.draw_rect(b, theme.page_color("sound"), m.radius, "line", 1.5) end
    draw_wave_icon(wave, rect.new(b.x + 12, b.y + 6, b.w - 24, b.h * 0.5), on and c.text or c.text_muted)
    ui.draw_text(WAVE_NAMES[k], rect.new(b.x, b.y + b.h * 0.55, b.w, b.h * 0.45), theme.fonts.small, on and c.text or c.text_muted, "center")
    if hovered then ui.set_cursor("hand") end
    if clicked then p.wave = wave changed(name) sfx.play_params(p) end
  end

  -- The dials, two columns.
  local half = math.floor((r.w - 16) / 2)
  local rows = math.ceil(#synth.PARAMS / 2)
  for k = 1, rows do
    local rr = ui.next(m.row)
    for col = 0, 1 do
      local spec = synth.PARAMS[(k - 1) * 2 + col + 1]
      if spec then
        local key = spec[1]
        local cr = rect.new(rr.x + col * (half + 16), rr.y, half, rr.h)
        local step = (spec[4] - spec[3]) > 10 and 1 or 0.005
        local fmt
        if key == "pitch" or key == "pitch_end" then fmt = function(v) return math.floor(v) .. " Hz" end
        elseif key == "length" or key == "attack" then fmt = function(v) return string.format("%.2fs", v) end
        else fmt = function(v) return string.format("%.2f", v) end end
        local v, ch = ui.slider("prm:" .. key, p[key], { rect = cr, min = spec[3], max = spec[4], step = step,
          label = PARAM_NAMES[key] .. "  " .. fmt(p[key]), label_weight = 0.45, format = fmt })
        ui.interact(ui.id("prm-tip:" .. key), rect.new(cr.x, cr.y, cr.w * 0.45, cr.h))
        ui.tooltip(spec[5])
        if ch then
          p[key] = v
          if key == "pitch" and love.keyboard.isDown("lshift", "rshift") then p.pitch_end = v end
          changed(name)
          S.play_on_release = true
        end
      end
    end
  end
  if p.arp then
    local ar = ui.row({ 1, "150" })
    ui.draw_text("It also steps through notes: " .. table.concat(p.arp, ", "), ar[1], theme.fonts.small, c.text_faint, "left")
    if ui.button("Remove the steps", { rect = ar[2], variant = "ghost", id = "snd:noarp" }) then p.arp = nil changed(name) end
  end
  local wf = ui.next(math.max(60, r.y + r.h - ui.current_layout().y))
  waveform(wf, p)
  ui.end_layout()
  if S.play_on_release and not ui.input.down[1] then
    S.play_on_release = false
    sfx.play_params(p)
  end
end

-- ------------------------------------------------------------- song page ---

local function song_page(r, app, s, name)
  local c, m = theme.colors, theme.m
  local song = s.song
  local inner = rect.copy(r)
  local head = rect.cut_top(inner, m.row + 8)
  rect.cut_top(inner, 8)
  ui.icon("sound", head.x + 12, head.y + head.h / 2, 18, theme.page_color("sound"))
  ui.draw_text(name, rect.new(head.x + 30, head.y, head.w, head.h), theme.fonts.title, c.text, "left")
  local pb = rect.new(head.x + head.w - 130 * theme.zoom, head.y, 130 * theme.zoom, head.h)
  if ui.button(S.playing and "Stop" or "Play", { rect = pb, icon = S.playing and "stop" or "play", variant = "primary",
    color = theme.page_color("sound"), id = "song:play", tooltip = "Play the song, over and over (Space)" }) then snd.play(app) end
  local use = "music(\"" .. name .. "\")"
  local ur = rect.new(pb.x - 210 * theme.zoom - 8, head.y, 210 * theme.zoom, head.h)
  if ui.button(use, { rect = ur, variant = "ghost", id = "song:copy", font = theme.fonts.mono_small,
    tooltip = "Copy this, to play the song in code" }) then
    love.system.setClipboardText(use)
    app.toast("Copied " .. use, "success")
  end

  -- Tempo and length.
  local bar = rect.cut_top(inner, m.row)
  rect.cut_top(inner, 8)
  local tr = rect.cut_left(bar, 260 * theme.zoom)
  local tempo, tch = ui.slider("song:tempo", song.tempo, { rect = tr, min = 40, max = 240, step = 1,
    label = "Speed  " .. math.floor(song.tempo), label_weight = 0.4,
    format = function(v) return math.floor(v) .. " beats a minute" end })
  if tch then song.tempo = tempo changed(name) end
  rect.cut_left(bar, 16)
  ui.draw_text("Bars", rect.cut_left(bar, 40 * theme.zoom), theme.fonts.body, c.text_muted, "left")
  if ui.icon_button("minus", { rect = rect.cut_left(bar, m.row), id = "song:less", framed = true, disabled = song.bars <= 1 }) then
    song.bars = song.bars - 1 changed(name)
  end
  ui.draw_text(tostring(song.bars), rect.cut_left(bar, 36), theme.fonts.label, c.text, "center")
  if ui.icon_button("plus", { rect = rect.cut_left(bar, m.row), id = "song:more", framed = true, disabled = song.bars >= 64 }) then
    song.bars = song.bars + 1 changed(name)
  end

  -- The four tracks.
  local tracks = rect.cut_top(inner, math.floor(m.row * 1.3))
  rect.cut_top(inner, 8)
  local cols = rect.columns(tracks, { 1, 1, 1, 1 }, 8)
  local TRACK_COLORS = { c.coral, c.sky, c.mint, c.sunflower }
  local ins_names = {}
  for k, ins in ipairs(synth.INSTRUMENTS) do ins_names[k] = ins.name end
  for k, t in ipairs(song.tracks) do
    local tr2 = cols[k]
    local sel = S.track == k
    local hovered, _, clicked = ui.interact(ui.id("track:" .. k), tr2)
    ui.draw_rect(tr2, sel and theme.alpha(TRACK_COLORS[k], 0.22) or (hovered and c.surface_hover or c.surface), m.radius)
    if sel then ui.draw_rect(tr2, TRACK_COLORS[k], m.radius, "line", 1.5) end
    lg.setColor(TRACK_COLORS[k])
    lg.circle("fill", tr2.x + 12, tr2.y + tr2.h / 2, 5, 16)
    local idx = 1
    for n, nm in ipairs(ins_names) do if nm == t.instrument then idx = n end end
    local dd = rect.new(tr2.x + 22, tr2.y + 4, tr2.w - 22 - m.row - 8, tr2.h - 8)
    local ni, nch = ui.dropdown("ins:" .. k, idx, ins_names, { rect = dd })
    if nch then t.instrument = ins_names[ni] changed(name) S.track = k end
    if ui.icon_button(t.mute and "mute" or "volume", { rect = rect.new(tr2.x + tr2.w - m.row - 4, tr2.y + (tr2.h - m.row) / 2, m.row, m.row),
      id = "mute:" .. k, tooltip = t.mute and "Muted: click to hear it" or "Click to mute this track" }) then
      t.mute = not t.mute changed(name)
    end
    if clicked then S.track = k end
  end

  -- The piano roll: notes up the side, time along the bottom.
  local roll = inner
  ui.draw_rect(roll, theme.mix(c.window, c.panel, 0.4), m.radius)
  local keys_w = math.floor(54 * theme.zoom)
  local rh = math.floor(16 * theme.zoom)
  local total = synth.total_steps(song)
  local grid = rect.new(roll.x + keys_w, roll.y + 4, roll.w - keys_w - 4, roll.h - 8)
  local sw = math.max(8, math.floor(grid.w / total))
  local rows = HIGH - LOW + 1
  if not S.scroll then S.scroll = math.max(0, (HIGH - 72) * rh - grid.h / 2) end
  local max_scroll = math.max(0, rows * rh - grid.h)
  local hovered_roll = ui.mouse_in(roll)
  if hovered_roll and ui.input.wheel_y ~= 0 then
    S.scroll = S.scroll - ui.input.wheel_y * rh * 3
    ui.input.wheel_y = 0
  end
  S.scroll = math.max(0, math.min(max_scroll, S.scroll))
  local function row_y(note) return grid.y + (HIGH - note) * rh - S.scroll end
  local function note_at(y) return HIGH - math.floor((y - grid.y + S.scroll) / rh) end
  local function step_at(x) return math.floor((x - grid.x) / sw) end

  ui.push_clip(roll)
  for note = LOW, HIGH do
    local y = row_y(note)
    if y + rh >= roll.y and y <= roll.y + roll.h then
      local black = ({ [1] = true, [3] = true, [6] = true, [8] = true, [10] = true })[note % 12]
      lg.setColor(black and theme.alpha(c.text, 0.03) or theme.alpha(c.text, 0.0))
      lg.rectangle("fill", grid.x, y, sw * total, rh)
      -- The keyboard down the side.
      lg.setColor(black and theme.mix(c.window, c.text, 0.1) or theme.mix(c.surface, c.text, 0.75))
      lg.rectangle("fill", roll.x + 4, y + 1, keys_w - 10, rh - 1, 2, 2)
      if note % 12 == 0 then
        ui.draw_text(synth.note_name(note), rect.new(roll.x + 6, y, keys_w - 14, rh), theme.fonts.small,
          black and c.text or theme.mix(c.window, c.text, 0.2), "right")
        lg.setColor(theme.alpha(c.text, 0.12))
        lg.line(grid.x, y + rh + 0.5, grid.x + sw * total, y + rh + 0.5)
      end
    end
  end
  -- Beats and bars.
  for st = 0, total do
    local x = grid.x + st * sw + 0.5
    local a = st % (song.steps * 4) == 0 and 0.3 or (st % song.steps == 0 and 0.13 or 0.05)
    lg.setColor(theme.alpha(c.text, a))
    lg.line(x, grid.y, x, grid.y + grid.h)
  end
  -- Notes: the chosen track bright, the others faint behind.
  for k, t in ipairs(song.tracks) do
    if k ~= S.track then
      lg.setColor(theme.alpha(TRACK_COLORS[k], t.mute and 0.1 or 0.25))
      for _, n in ipairs(t.notes) do
        lg.rectangle("fill", grid.x + n[1] * sw + 1, row_y(n[2]) + 1, n[3] * sw - 2, rh - 2, 3, 3)
      end
    end
  end
  local track = song.tracks[S.track]
  for _, n in ipairs(track.notes) do
    local nr = rect.new(grid.x + n[1] * sw + 1, row_y(n[2]) + 1, n[3] * sw - 2, rh - 2)
    ui.draw_rect(nr, TRACK_COLORS[S.track], 3)
    lg.setColor(theme.alpha(c.window, 0.35))
    lg.rectangle("fill", nr.x + nr.w - 4, nr.y + 2, 2, nr.h - 4)
  end
  -- Where the song is, while it plays.
  local t_now = S.playing and sfx.music_time()
  if t_now then
    local st = t_now / synth.step_seconds(song)
    lg.setColor(c.text)
    lg.setLineWidth(2)
    lg.line(grid.x + st * sw, grid.y, grid.x + st * sw, grid.y + grid.h)
    lg.setLineWidth(1)
  end
  ui.pop_clip()

  -- Adding, stretching, moving and removing notes.
  local id = ui.id("roll")
  local gr = rect.new(grid.x, grid.y, math.min(grid.w, sw * total), grid.h)
  local hovered, pressed, _, held = ui.interact(id, gr)
  local mx, my = ui.input.mx, ui.input.my
  local note, step = note_at(my), step_at(mx)
  local ins = synth.instrument(track.instrument)
  local function preview(nt)
    local f = synth.hz(nt)
    if ins.wave == "noise" then f = f * 8 end
    sfx.play_params({ wave = ins.wave, pitch = f, pitch_end = f, length = 0.25, attack = ins.attack, fade = ins.fade,
      volume = ins.volume * 0.8 })
  end
  local function note_under()
    for i = #track.notes, 1, -1 do
      local n = track.notes[i]
      if n[2] == note and step >= n[1] and step < n[1] + n[3] then return i, n end
    end
  end
  if hovered then
    ui.set_cursor("crosshair")
    local _, n = note_under()
    if n and mx > grid.x + (n[1] + n[3]) * sw - 6 then ui.set_cursor("sizewe") end
    if note >= LOW and note <= HIGH then
      ui.tooltip(synth.note_name(note) .. ". Click to add a note; drag its end to make it longer. Right-click removes.", id)
    end
  end
  if pressed and note >= LOW and note <= HIGH and step >= 0 and step < total then
    local i, n = note_under()
    if n then
      if mx > grid.x + (n[1] + n[3]) * sw - 6 then
        S.drag = { kind = "stretch", note = n }
      else
        S.drag = { kind = "move", note = n, dstep = step - n[1], start_note = n[2] }
      end
    else
      local new = { step, note, 1 }
      track.notes[#track.notes + 1] = new
      S.drag = { kind = "stretch", note = new }
      changed(name)
    end
    preview(note)
  end
  if ui.right_clicked(gr, id) then
    local i = note_under()
    if i then table.remove(track.notes, i) changed(name) end
  end
  local d = S.drag
  if d and held then
    local n = d.note
    if d.kind == "stretch" then
      local len = math.max(1, math.min(total - n[1], step - n[1] + 1))
      if len ~= n[3] then n[3] = len changed(name) end
    else
      local ns = math.max(0, math.min(total - n[3], step - d.dstep))
      local nn = math.max(LOW, math.min(HIGH, note))
      if ns ~= n[1] or nn ~= n[2] then
        if nn ~= n[2] then preview(nn) end
        n[1], n[2] = ns, nn
        changed(name)
      end
    end
  elseif d and not held then
    S.drag = nil
    if S.playing then sfx.music(song, 0.8) end -- hear the change
  end
end

-- ------------------------------------------------------------- sidebar ---

local function sound_menu(app, name)
  local s = sound_of(app, name)
  local use = s and s.kind == "song" and ("music(\"" .. name .. "\")") or ("play(\"" .. name .. "\")")
  return {
    { label = "Copy " .. use, run = function() love.system.setClipboardText(use) app.toast("Copied " .. use, "success") end },
    { label = "Rename…", run = function() S.dialog = { kind = "rename", old = name, name = name, fresh = true } end },
    { separator = true },
    { label = "Delete…", run = function() S.dialog = { kind = "delete", name = name } end },
  }
end

local function sidebar(r, app)
  local c, m = theme.colors, theme.m
  ui.begin_layout(r, { gap = 2 })
  local head = ui.next(m.row)
  ui.draw_text("Sounds", head, theme.fonts.label, c.text_muted, "left", 4)
  local plus = rect.new(head.x + head.w - m.row, head.y, m.row, m.row)
  if ui.icon_button("plus", { rect = plus, id = "snd:new", tooltip = "A new sound effect or song" }) then
    ui.open_menu("snd:newmenu", {
      { label = "Sound effect…", run = function() snd.new_sound("effect") end },
      { label = "Song…", run = function() snd.new_sound("song") end },
    }, rect.new(plus.x, plus.y + plus.h + 4, 0, 0))
  end
  for _, name in ipairs(S.names) do
    local s = sound_of(app, name)
    local row = ui.next(math.floor(30 * theme.zoom))
    local id = ui.id("sndl:" .. name)
    local hovered, _, clicked = ui.interact(id, row)
    local sel = S.current == name
    if sel then ui.draw_rect(row, theme.alpha(theme.page_color("sound"), 0.2), m.radius - 2)
    elseif hovered then ui.draw_rect(row, c.surface_hover, m.radius - 2) end
    ui.icon(s and s.kind == "song" and "sound" or "volume", row.x + 14, row.y + row.h / 2, 13,
      sel and theme.page_color("sound") or c.text_faint)
    ui.draw_text(name, rect.new(row.x + 28, row.y, row.w - 36, row.h), sel and theme.fonts.label or theme.fonts.body,
      sel and c.text or c.text_muted, "left")
    if hovered then ui.set_cursor("hand") ui.tooltip("Right-click to copy its code, rename or delete") end
    if clicked then snd.open(app, name) end
    if ui.right_clicked(row, id) then ui.context_menu(sound_menu(app, name)) end
  end
  ui.space(10)
  ui.paragraph("Ready-made sounds work too, without making them: " .. table.concat(sfx.ORDER, ", ") .. ".",
    { color = c.text_faint, font = theme.fonts.small })
  ui.end_layout()
end

-- ------------------------------------------------------------- dialogs ---

local function name_problem(app, n, except)
  if n == "" then return "Give it a name" end
  if not project_mod.valid_name(n) then return "Use letters, numbers and _ only, starting with a letter" end
  if n ~= except and app.project:has_sound(n) then return "There's already one called " .. n end
  if sfx.PRESETS[n] then return "That's the name of a ready-made sound: pick another" end
end

local function dialogs(app)
  local d = S.dialog
  if not d then return end
  local c = theme.colors
  local function done() S.dialog = nil end
  if d.kind == "new" or d.kind == "rename" then
    local title = d.kind == "new" and (d.what == "song" and "New song" or "New sound effect") or ("Rename " .. d.old)
    local open = ui.modal("snd:" .. d.kind, true, { title = title, width = 440, height = 210 }, function(r, close)
      ui.begin_layout(r)
      if d.fresh then ui.set_focus(ui.id("name")) d.fresh = false end
      local n, _, sub = ui.text_input("name", d.name, { placeholder = d.what == "song" and "Theme, Boss, Calm…" or "Zap, Boing, Splash…",
        max_len = 40 })
      d.name = n:gsub("%s", "_")
      local problem = name_problem(app, d.name, d.old)
      local hint = d.kind == "rename" and "Code that uses the old name will need this one." or
        (d.what == "song" and ("Play it with music(\"" .. (d.name ~= "" and d.name or "…") .. "\")")
        or ("Play it with play(\"" .. (d.name ~= "" and d.name or "…") .. "\")"))
      ui.label(problem and d.name ~= "" and problem or hint, { font = theme.fonts.small,
        color = problem and d.name ~= "" and c.danger or c.text_faint })
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "sdlg:cancel" }) then close() done() end
      local ok = not problem and (d.kind == "new" or d.name ~= d.old)
      if ui.button(d.kind == "new" and "Make it" or "Rename", { rect = cols[3], variant = "primary", color = theme.page_color("sound"),
        id = "sdlg:ok", disabled = not ok }) or (ok and sub) then
        close()
        done()
        if d.kind == "new" then
          local made, err = app.project:add_sound(d.name, d.what, synth.preset("coin", love.math.random))
          if made then
            refresh(app)
            snd.open(app, d.name)
            require("app.pages.play").sound_saved(app)
          else
            app.toast("Couldn't make it: " .. tostring(err), "danger")
          end
        else
          save_now(app, d.old)
          if app.project:rename_sound(d.old, d.name) then
            S.sounds[d.name], S.sounds[d.old] = S.sounds[d.old], nil
            if S.current == d.old then S.current = d.name end
            refresh(app)
            require("app.pages.play").sound_saved(app)
          end
        end
      end
      ui.end_layout()
    end)
    if not open then done() end
  elseif d.kind == "delete" then
    local open = ui.modal("snd:delete", true, { title = "Delete " .. d.name .. "?", width = 420, height = 190 }, function(r, close)
      ui.begin_layout(r)
      ui.paragraph("Code that plays it will need changing.")
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "sdel:cancel" }) then close() done() end
      if ui.button("Delete", { rect = cols[3], variant = "danger", id = "sdel:ok" }) then
        close()
        done()
        if S.current == d.name and S.playing then sfx.stop_music() S.playing = false end
        S.pending[d.name], S.sounds[d.name] = nil, nil
        app.project:delete_sound(d.name)
        refresh(app)
        if S.current == d.name then S.current = S.names[1] end
        require("app.pages.play").sound_saved(app)
      end
      ui.end_layout()
    end)
    if not open then done() end
  end
end

function snd.new_sound(what)
  S.dialog = { kind = "new", what = what or "effect", name = "", fresh = true }
end

-- ------------------------------------------------------------------ page ---

function snd.draw(r, app)
  if not snd.ensure(app) then return end
  local c, m = theme.colors, theme.m
  local inner = rect.inset(r, m.pad)
  local side = rect.cut_left(inner, math.floor(math.min(220 * theme.zoom, inner.w * 0.2)))
  rect.cut_left(inner, m.gap)
  ui.draw_rect(side, c.panel_header, m.radius)
  ui.push_clip(side)
  sidebar(rect.inset(side, 8), app)
  ui.pop_clip()
  if S.current and not app.project:has_sound(S.current) then S.current = S.names[1] end
  local s = sound_of(app)
  if not s then
    ui.begin_layout(rect.center(inner, math.min(inner.w, 460 * theme.zoom), 240 * theme.zoom))
    local l = ui.current_layout()
    ui.icon("sound", l.r.x + l.r.w / 2, l.y + 24, 40, theme.page_color("sound"))
    ui.space(56)
    ui.label("Make some noise", { font = theme.fonts.title, align = "center" })
    ui.paragraph("Sound effects for jumps, coins and crashes, and songs to play along.", { align = "center" })
    ui.space(8)
    local row = ui.row({ 1, "170", "170", 1 })
    if ui.button("Sound effect", { rect = row[2], icon = "volume", variant = "primary", color = theme.page_color("sound"),
      id = "snd:first" }) then snd.new_sound("effect") end
    if ui.button("Song", { rect = row[3], icon = "sound", id = "snd:firstsong" }) then snd.new_sound("song") end
    ui.end_layout()
    dialogs(app)
    return
  end
  ui.push_clip(inner)
  if s.kind == "effect" then effect_page(inner, app, s, S.current) else song_page(inner, app, s, S.current) end
  ui.pop_clip()
  dialogs(app)
end

function snd.is_song(app)
  local s = snd.ensure(app) and sound_of(app)
  return s and s.kind == "song"
end

return snd
