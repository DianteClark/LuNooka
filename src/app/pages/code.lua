-- The Code page: every object's code, with the game running beside it.
--
--   left:   the objects, and the events in the one that's open
--           (or "Search everywhere", Ctrl+Shift+F)
--   middle: the editor (see app/code/editor.lua)
--   right:  the game, live, updating as you type
--
-- Code saves itself a moment after you stop typing.
local ui = require("ui")
local rect = require("ui.rect")
local editor = require("app.code.editor")
local assist = require("app.code.assist")
local Buffer = require("core.textbuffer")
local templates = require("core.templates")
local project_mod = require("core.project")
local sandbox = require("engine.sandbox")
local errors = require("engine.errors")
local world = require("engine.world")
local palette = require("engine.palette")
local settings = require("util.settings")

local theme = ui.theme
local lg = love.graphics

local code = { id = "code", title = "Code", icon = "code" }

local SAVE_DELAY = 0.35
-- Mistakes show up once you pause, not while you're still typing a word.
local CHECK_DELAY = 0.9

local S

local function reset()
  S = {
    slug = nil,
    editors = {},      -- name → editor
    current = nil,
    pending = {},      -- name → seconds since the last change (unsaved)
    checks = {},       -- name → seconds since the last change (not checked yet)
    errors = {},       -- name → { typing mistakes }
    mode = "objects",  -- or "search"
    search = { query = "", replace = "", case = false, word = false, results = nil },
    dialog = nil,
    objects = {},
    ctx = { objects = {}, game_fields = {} },
    ctx_timer = 0,
  }
end
reset()

-- ------------------------------------------------------------- objects ---

local function refresh_objects(app)
  S.objects = app.project:object_names()
  S.ctx.objects = S.objects
  S.ctx.sprites = app.project:sprite_names()
  S.ctx.maps = app.project:map_names()
  S.ctx.effects, S.ctx.songs = {}, {}
  for _, n in ipairs(app.project:sound_names()) do
    local snd = app.project:read_sound(n)
    if snd then table.insert(snd.kind == "song" and S.ctx.songs or S.ctx.effects, n) end
  end
  local anims, seen = {}, {}
  for _, meta in pairs(app.project:sprite_metas()) do
    for _, a in ipairs(meta.animations or {}) do
      if not seen[a.name] then seen[a.name] = true anims[#anims + 1] = a.name end
    end
  end
  table.sort(anims)
  S.ctx.anims = anims
  S.ctx.game_fields = assist.game_fields(code.sources(app))
end

local function object_color(name)
  if name == "Game" then return theme.colors.text_muted end
  for i, n in ipairs(S.objects) do
    if n == name then
      local col = palette.resolve(world.DEFAULT_COLORS[(i - 1) % #world.DEFAULT_COLORS + 1])
      return col
    end
  end
  return theme.colors.text_muted
end

-- The latest code of every object (what's in the editors, even if not saved yet).
function code.sources(app)
  local out = {}
  for _, name in ipairs(app.project:object_names()) do
    local ed = S.editors[name]
    out[#out + 1] = { name = name, text = ed and ed.buf:text() or (app.project:read_code(name) or "") }
  end
  return out
end

function code.ensure(app)
  local p = app.project
  if not p then
    if S.slug then reset() end
    return false
  end
  if S.slug ~= p.slug then
    reset()
    S.slug = p.slug
    refresh_objects(app)
    S.current = S.objects[1]
    -- Look for typing mistakes everywhere straight away.
    for _, name in ipairs(S.objects) do S.checks[name] = CHECK_DELAY end
  end
  return true
end

local function editor_for(app, name)
  local ed = S.editors[name]
  if not ed then
    ed = editor.new(app.project:read_code(name) or "")
    S.editors[name] = ed
  end
  return ed
end

-- Opens an object's code (at a line, if given).
function code.open(app, name, line)
  if not code.ensure(app) then return false end
  if not app.project:has_object(name) then return false end
  S.current = name
  S.mode = S.mode == "search" and "search" or "objects"
  local ed = editor_for(app, name)
  if line then ed:goto_line(line) end
  ed.focus_next = true
  app.go("code")
  return true
end

function code.current_editor()
  return S.current and S.editors[S.current]
end

-- For the Edit menu: undo in the code when the Code page is showing.
function code.undo()
  local ed = code.current_editor()
  if ed and ed.buf:undo() then ed.changed_by_key = true ed.want_visible = true return true end
  return false
end

function code.redo()
  local ed = code.current_editor()
  if ed and ed.buf:redo() then ed.changed_by_key = true ed.want_visible = true return true end
  return false
end

function code.open_find(replace)
  local ed = code.current_editor()
  if ed then ed:open_find(replace) end
end

function code.open_search()
  S.mode = "search"
  S.search.focus = true
  local ed = code.current_editor()
  local sel = ed and ed.buf:selected_text() or ""
  if sel ~= "" and not sel:find("\n") then S.search.query = sel S.search.results = nil end
end

function code.toggle_preview()
  settings.set("code_preview", not settings.get("code_preview"))
end

function code.preview_shown() return settings.get("code_preview") end

-- ------------------------------------------------------------ saving ---

local function save_now(app, name)
  local ed = S.editors[name]
  if not ed then return end
  local ok, err = app.project:write_code(name, ed.buf:text())
  if ok then
    ed.buf:mark_saved()
    S.pending[name] = nil
  else
    app.toast("Couldn't save " .. name .. ": " .. tostring(err), "danger")
  end
  return ok
end

-- True if every object's code can be read (no typing mistakes).
local function all_readable(app)
  for _, src in ipairs(code.sources(app)) do
    if src.name ~= "Tests" and not sandbox.compile(src.text, src.name) then return false end
  end
  return true
end

-- Tells the game about saved code. Code with a typing mistake isn't sent:
-- the game keeps running the last code that worked, without a fuss.
local function send_to_game(app)
  local play = require("app.pages.play")
  if all_readable(app) then play.code_saved(app) else play.code_saved(app, true) end
end

function code.save_all(app)
  local any = false
  for name in pairs(S.pending) do
    if save_now(app, name) then any = true end
  end
  if any then
    refresh_objects(app)
    send_to_game(app)
  end
end

function code.has_unsaved() return next(S.pending) ~= nil end

-- Checks code for typing mistakes, as you type.
local function check(app, name)
  local ed = S.editors[name]
  local text = ed and ed.buf:text() or app.project:read_code(name)
  if not text then return end
  local _, err = sandbox.compile(text, name)
  if err then
    local obj, line, rest = tostring(err):match("^([%w_]+):(%d+): (.*)$")
    local e = errors.explain({ message = rest or err, object = obj or name, line = tonumber(line) }, {})
    S.errors[name] = { { line = e.line, title = e.title, text = e.text } }
  else
    S.errors[name] = nil
  end
end

function code.update(dt, app)
  if not code.ensure(app) then return end
  local saved_any = false
  for name, t in pairs(S.pending) do
    t = t + dt
    S.pending[name] = t
    if t >= SAVE_DELAY then
      if save_now(app, name) then saved_any = true end
    end
  end
  for name, t in pairs(S.checks) do
    t = t + dt
    S.checks[name] = t
    if t >= CHECK_DELAY then
      S.checks[name] = nil
      check(app, name)
    end
  end
  if saved_any then
    S.ctx.game_fields = assist.game_fields(code.sources(app))
    send_to_game(app)
  end
  -- Objects can change on disk (another editor, or a copy): look now and then.
  S.ctx_timer = S.ctx_timer + dt
  if S.ctx_timer > 2 then
    S.ctx_timer = 0
    refresh_objects(app)
  end
end

-- ------------------------------------------------------------ dialogs ---

local function name_problem(app, name, except)
  if name == "" then return "Give it a name" end
  if not project_mod.valid_name(name) then return "Use letters, numbers and _ only, starting with a letter" end
  if name ~= except and app.project:has_object(name) then return "There's already one called " .. name end
end

local function draw_dialogs(app)
  local d = S.dialog
  if not d then return end
  local c, m = theme.colors, theme.m
  if d.kind == "new" then
    local height = 230 + #templates.order * math.floor(40 * theme.zoom)
    local open = ui.modal("code:new", true, { title = "New object", width = 540, height = height }, function(r, close)
      local enter = false
      for _, ev in ipairs(ui.input.keys) do if ev.key == "return" or ev.key == "kpenter" then enter = true end end
      ui.begin_layout(r)
      if d.fresh then ui.set_focus(ui.id("name")) d.fresh = false end
      local name, _, submitted = ui.text_input("name", d.name, { placeholder = "A name, like Coin or Player", max_len = 40 })
      d.name = name:gsub("%s", "_")
      local problem = name_problem(app, d.name)
      ui.label(problem and d.name ~= "" and problem or "Its code will be in " .. (d.name ~= "" and d.name or "…") .. ".lua",
        { font = theme.fonts.small, color = problem and d.name ~= "" and c.danger or c.text_faint })
      ui.space(4)
      ui.label("Start from", { font = theme.fonts.label })
      for _, kind in ipairs(templates.order) do
        local t = templates[kind]
        local row = ui.next(math.floor(38 * theme.zoom))
        local hovered, _, clicked = ui.interact(ui.id("tpl:" .. kind), row)
        local sel = d.template == kind
        ui.draw_rect(row, sel and theme.alpha(c.lavender, 0.2) or (hovered and c.surface_hover or c.surface), m.radius - 2)
        if sel then ui.draw_rect(row, c.lavender, m.radius - 2, "line", 1.5) end
        ui.draw_text(t.label, rect.new(row.x, row.y, row.w * 0.38, row.h), theme.fonts.label, c.text, "left", 12)
        ui.draw_text(t.about, rect.new(row.x + row.w * 0.38, row.y, row.w * 0.62, row.h), theme.fonts.small, c.text_muted, "left", 4)
        if clicked then d.template = kind end
        if hovered then ui.set_cursor("hand") end
      end
      ui.space(4)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "new:cancel" }) then close() S.dialog = nil end
      local ok = not problem
      if (ui.button("Make it", { rect = cols[3], variant = "primary", color = c.lavender, id = "new:ok", disabled = not ok })
        or ((submitted or enter) and ok)) then
        local done, err = app.project:add_object(d.name, templates.make(d.template, d.name))
        close()
        S.dialog = nil
        if done then
          refresh_objects(app)
          code.open(app, d.name)
          app.toast("Made " .. d.name .. ". To add it to the game: spawn(\"" .. d.name .. "\", 100, 50)", "success")
        else
          app.toast("Couldn't make it: " .. tostring(err), "danger")
        end
      end
      ui.end_layout()
    end)
    if not open then S.dialog = nil end
  elseif d.kind == "rename" then
    local open = ui.modal("code:rename", true, { title = "Rename " .. d.old, width = 460, height = 240 }, function(r, close)
      ui.begin_layout(r)
      if d.fresh then ui.set_focus(ui.id("name")) d.fresh = false end
      local name, _, submitted = ui.text_input("name", d.name, { max_len = 40 })
      d.name = name:gsub("%s", "_")
      local problem = name_problem(app, d.name, d.old)
      ui.label(problem or ("Places that say \"" .. d.old .. "\" in quotes will change too."),
        { font = theme.fonts.small, color = problem and c.danger or c.text_faint })
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "ren:cancel" }) then close() S.dialog = nil end
      local ok = not problem and d.name ~= d.old
      if ui.button("Rename", { rect = cols[3], variant = "primary", color = c.lavender, id = "ren:ok", disabled = not ok })
        or (submitted and ok) then
        close()
        S.dialog = nil
        code.rename(app, d.old, d.name)
      end
      ui.end_layout()
    end)
    if not open then S.dialog = nil end
  elseif d.kind == "delete" then
    local open = ui.modal("code:delete", true, { title = "Delete " .. d.name .. "?", width = 460, height = 210 }, function(r, close)
      ui.begin_layout(r)
      ui.paragraph("Its code goes too. Anything that spawns a " .. d.name .. " will need changing.")
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "del:cancel" }) then close() S.dialog = nil end
      if ui.button("Delete", { rect = cols[3], variant = "danger", id = "del:ok" }) then
        close()
        S.dialog = nil
        S.pending[d.name] = nil
        S.editors[d.name] = nil
        S.errors[d.name] = nil
        app.project:delete_object(d.name)
        refresh_objects(app)
        if S.current == d.name then S.current = S.objects[1] end
        require("app.pages.play").code_saved(app)
        app.toast("Deleted " .. d.name, "info")
      end
      ui.end_layout()
    end)
    if not open then S.dialog = nil end
  elseif d.kind == "line" then
    local open = ui.modal("code:line", true, { title = "Go to line", width = 360, height = 170 }, function(r, close)
      ui.begin_layout(r)
      if d.fresh then ui.set_focus(ui.id("n")) d.fresh = false end
      local ed = code.current_editor()
      local n, _, submitted = ui.text_input("n", d.text, { placeholder = "1 to " .. (ed and ed.buf:count() or 1), max_len = 6 })
      d.text = n:gsub("%D", "")
      if submitted and tonumber(d.text) and ed then
        close()
        S.dialog = nil
        ed:goto_line(tonumber(d.text))
        ed.focus_next = true
      end
      ui.end_layout()
    end)
    if not open then S.dialog = nil end
  end
end

function code.new_object()
  S.dialog = { kind = "new", name = "", template = "empty", fresh = true }
end

function code.goto_line()
  S.dialog = { kind = "line", text = "", fresh = true }
end

function code.rename(app, old, new)
  save_now(app, old)
  local ok, err = app.project:rename_object(old, new)
  if not ok then app.toast("Couldn't rename it: " .. tostring(err), "danger") return end
  -- "Old" in quotes, anywhere, becomes "New".
  local changed = 0
  for _, name in ipairs(app.project:object_names()) do
    local n = name == new and old or name
    local ed = S.editors[n] or editor_for(app, name)
    if n ~= name then S.editors[n] = nil S.editors[name] = ed end
    local count = ed.buf:replace_all("\"" .. old .. "\"", "\"" .. new .. "\"", { case = true })
      + ed.buf:replace_all("'" .. old .. "'", "'" .. new .. "'", { case = true })
    if count > 0 then
      changed = changed + count
      save_now(app, name)
    end
  end
  -- Things placed on maps are renamed too.
  for _, mname in ipairs(app.project:map_names()) do
    local m = app.project:read_map(mname)
    if m and m:rename_objects(old, new) > 0 then app.project:write_map(mname, m) end
  end
  S.errors[old] = nil
  if S.current == old then S.current = new end
  refresh_objects(app)
  require("app.pages.play").code_saved(app)
  app.toast("Renamed to " .. new .. (changed > 0 and (", and changed " .. changed .. " places that used it") or ""), "success")
end

-- --------------------------------------------------------- the sidebar ---

local function object_menu(app, name)
  local items = {
    { label = "Rename…", enabled = name ~= "Game", run = function() S.dialog = { kind = "rename", old = name, name = name, fresh = true } end },
    { label = "Make a copy", enabled = name ~= "Game", run = function()
      save_now(app, name)
      local base = name .. "Copy"
      local new, n = base, 2
      while app.project:has_object(new) do new = base .. n n = n + 1 end
      local ok = app.project:add_object(new, app.project:read_code(name) or "")
      if ok then refresh_objects(app) code.open(app, new) end
    end },
    { separator = true },
    { label = "Delete…", enabled = name ~= "Game", run = function() S.dialog = { kind = "delete", name = name } end },
  }
  return items
end

local function draw_objects(r, app)
  local c, m = theme.colors, theme.m
  ui.begin_layout(r, { gap = 2 })
  local head = ui.next(m.row)
  ui.draw_text("Objects", head, theme.fonts.label, c.text_muted, "left", 4)
  local plus = rect.new(head.x + head.w - m.row, head.y, m.row, m.row)
  if ui.icon_button("plus", { rect = plus, id = "code:new", tooltip = "New object" }) then code.new_object() end
  local search = rect.new(plus.x - m.row - 2, head.y, m.row, m.row)
  if ui.icon_button("search", { rect = search, id = "code:search", tooltip = "Search every object (Ctrl+Shift+F)" }) then
    code.open_search()
  end
  local rh = math.floor(30 * theme.zoom)
  for _, name in ipairs(S.objects) do
    local row = ui.next(rh)
    local id = ui.id("obj:" .. name)
    local hovered, _, clicked = ui.interact(id, row)
    local sel = S.current == name
    if sel then ui.draw_rect(row, theme.alpha(theme.page_color("code"), 0.2), m.radius - 2)
    elseif hovered then ui.draw_rect(row, c.surface_hover, m.radius - 2) end
    local col = object_color(name)
    if name == "Game" then
      ui.icon("star", row.x + 14, row.y + row.h / 2, 13, c.sunflower)
    elseif name == "Tests" then
      ui.icon("check", row.x + 14, row.y + row.h / 2, 13, c.mint)
    else
      lg.setColor(col)
      lg.rectangle("fill", row.x + 9, row.y + row.h / 2 - 5, 10, 10, 3, 3)
    end
    local err = S.errors[name]
    local run_err = require("app.pages.play").current_error()
    local bad = err or (run_err and run_err.object == name)
    ui.draw_text(name, rect.new(row.x + 26, row.y, row.w - 50, row.h), sel and theme.fonts.label or theme.fonts.body,
      sel and c.text or c.text_muted, "left")
    if bad then
      lg.setColor(err and c.danger or c.warning)
      lg.circle("fill", row.x + row.w - 12, row.y + row.h / 2, 4, 16)
    elseif S.pending[name] then
      lg.setColor(c.text_faint)
      lg.circle("fill", row.x + row.w - 12, row.y + row.h / 2, 3, 16)
    end
    if hovered then ui.set_cursor("hand") end
    if clicked then code.open(app, name) end
    if ui.right_clicked(row, id) then ui.context_menu(object_menu(app, name)) end
    if hovered and name ~= "Game" then ui.tooltip("Right-click to rename, copy or delete") end
  end

  -- The functions in the open object: click to jump.
  local ed = code.current_editor()
  if ed then
    ui.space(10)
    local h2 = ui.next(m.row)
    ui.draw_text("In " .. S.current, h2, theme.fonts.label, c.text_muted, "left", 4)
    local list = assist.outline(ed.buf.lines)
    if #list == 0 then
      ui.label("No functions yet. Type \"upd\" and pick update.", { font = theme.fonts.small, color = c.text_faint })
    end
    local caret_l = ed.buf.carets[1].l
    local inside
    for _, o in ipairs(list) do if o.line <= caret_l then inside = o end end
    for _, o in ipairs(list) do
      local row = ui.next(math.floor(26 * theme.zoom))
      local hovered, _, clicked = ui.interact(ui.id("fn:" .. o.line), row)
      if inside == o then ui.draw_rect(row, theme.alpha(c.text, 0.06), m.radius - 2)
      elseif hovered then ui.draw_rect(row, c.surface_hover, m.radius - 2) end
      local col = o.event and c.coral or c.sky
      ui.draw_text(o.event and "e" or "f", rect.new(row.x + 6, row.y, 14, row.h), theme.fonts.mono_small, col, "center")
      lg.setFont(theme.fonts.mono_small)
      local label = o.name .. "(" .. o.params .. ")"
      ui.draw_text(label, rect.new(row.x + 24, row.y, row.w - 50, row.h), theme.fonts.mono_small, inside == o and c.text or c.text_muted, "left")
      ui.draw_text(tostring(o.line), rect.new(row.x, row.y, row.w - 6, row.h), theme.fonts.small, c.text_faint, "right")
      if clicked then
        ed:goto_line(o.line)
        ed.focus_next = true
      end
      if hovered then ui.set_cursor("hand") end
    end
  end
  ui.end_layout()
end

-- Search every object at once.
local function run_search(app)
  local s = S.search
  s.results = {}
  s.total = 0
  if s.query == "" then return end
  for _, src in ipairs(code.sources(app)) do
    local b = Buffer.new(src.text)
    local found = b:find_all(s.query, { case = s.case, word = s.word })
    if #found > 0 then
      s.results[#s.results + 1] = { name = src.name, matches = found, lines = b.lines }
      s.total = s.total + #found
    end
  end
end

local function draw_search(r, app)
  local c, m = theme.colors, theme.m
  local s = S.search
  ui.begin_layout(r, { gap = 6 })
  local head = ui.next(m.row)
  ui.draw_text("Search everywhere", head, theme.fonts.label, c.text_muted, "left", 4)
  if ui.icon_button("close", { rect = rect.new(head.x + head.w - m.row, head.y, m.row, m.row), id = "srch:close",
    tooltip = "Back to the objects" }) then
    S.mode = "objects"
  end
  if s.focus then ui.set_focus(ui.id("srch:q")) s.focus = false end
  local q, qc = ui.text_input("srch:q", s.query, { placeholder = "Find in every object", max_len = 200 })
  if qc then s.query = q s.results = nil end
  local rep = ui.text_input("srch:r", s.replace, { placeholder = "Replace with", max_len = 200 })
  s.replace = rep
  local row = ui.row({ "44", "44", 1 })
  if ui.button("Aa", { rect = row[1], id = "srch:case", variant = s.case and "primary" or "ghost", color = c.lavender,
    tooltip = "Match upper and lower case" }) then s.case = not s.case s.results = nil end
  if ui.button("W", { rect = row[2], id = "srch:word", variant = s.word and "primary" or "ghost", color = c.lavender,
    tooltip = "Whole words only" }) then s.word = not s.word s.results = nil end
  if not s.results then run_search(app) end
  if ui.button("Replace all", { rect = row[3], id = "srch:all", variant = "primary", color = c.lavender,
    disabled = (s.total or 0) == 0, tooltip = "Replace every match, in every object. Undo works in each one." }) then
    local n = 0
    for _, res in ipairs(s.results) do
      local ed = editor_for(app, res.name)
      n = n + ed.buf:replace_all(s.query, s.replace, { case = s.case, word = s.word })
      save_now(app, res.name)
    end
    s.results = nil
    refresh_objects(app)
    require("app.pages.play").code_saved(app)
    app.toast("Replaced " .. n .. (n == 1 and " match" or " matches"), "success")
  end
  local summary = s.query == "" and "Type to search" or
    ((s.total or 0) == 0 and "No matches" or (s.total .. (s.total == 1 and " match in " or " matches in ") .. #s.results ..
      (#s.results == 1 and " object" or " objects")))
  ui.label(summary, { font = theme.fonts.small, color = c.text_faint })
  local rest = ui.next(math.max(0, r.y + r.h - ui.current_layout().y))
  ui.end_layout()
  if not s.results or #s.results == 0 then return end
  ui.begin_scroll("srch:list", rest, { gap = 2 })
  local mono = theme.fonts.mono_small
  for _, res in ipairs(s.results) do
    local hr = ui.next(math.floor(26 * theme.zoom))
    lg.setColor(object_color(res.name))
    lg.rectangle("fill", hr.x + 4, hr.y + hr.h / 2 - 4, 8, 8, 2, 2)
    ui.draw_text(res.name .. "  ·  " .. #res.matches, rect.new(hr.x + 18, hr.y, hr.w, hr.h), theme.fonts.label, c.text, "left")
    for i, mt in ipairs(res.matches) do
      if i > 50 then
        ui.label("…and " .. (#res.matches - 50) .. " more", { font = theme.fonts.small, color = c.text_faint })
        break
      end
      local row = ui.next(math.floor(24 * theme.zoom))
      local hovered, _, clicked = ui.interact(ui.id("hit:" .. res.name .. ":" .. i), row)
      if hovered then ui.draw_rect(row, c.surface_hover, 4) ui.set_cursor("hand") end
      local line = res.lines[mt.l]
      local start = math.max(0, mt.c1 - 14)
      local pre = (start > 0 and "…" or "") .. line:sub(start + 1, mt.c1):gsub("^%s+", "")
      local hit = line:sub(mt.c1 + 1, mt.c2)
      local post = line:sub(mt.c2 + 1)
      local x = row.x + 30
      local y = row.y + (row.h - mono:getHeight()) / 2
      ui.draw_text(tostring(mt.l), rect.new(row.x, row.y, 24, row.h), theme.fonts.small, c.text_faint, "right")
      ui.push_clip(row)
      lg.setFont(mono)
      lg.setColor(c.text_muted)
      lg.print(pre, x, y)
      x = x + mono:getWidth(pre)
      lg.setColor(theme.alpha(c.sunflower, 0.3))
      lg.rectangle("fill", x - 1, row.y + 3, mono:getWidth(hit) + 2, row.h - 6, 3, 3)
      lg.setColor(c.text)
      lg.print(hit, x, y)
      x = x + mono:getWidth(hit)
      lg.setColor(c.text_muted)
      lg.print(post, x, y)
      ui.pop_clip()
      if clicked then
        code.open(app, res.name)
        local ed = S.editors[res.name]
        ed:goto_line(mt.l)
        ed.buf.carets = { { al = mt.l, ac = mt.c1, l = mt.l, c = mt.c2 } }
        ed.focus_next = true
      end
    end
    ui.space(6)
  end
  ui.end_scroll()
end

-- -------------------------------------------------------------- the page ---

local function errors_for(name)
  local list = {}
  for _, e in ipairs(S.errors[name] or {}) do list[#list + 1] = e end
  local run_err = require("app.pages.play").current_error()
  if run_err and run_err.object == name and run_err.line then
    local dup = false
    for _, e in ipairs(list) do if e.line == run_err.line then dup = true end end
    if not dup then
      list[#list + 1] = { line = run_err.line, title = run_err.title, text = run_err.text, runtime = true }
    end
  end
  return list
end

local function status_line(r, ed)
  local c = theme.colors
  local b = ed.buf
  local k = b.carets[#b.carets]
  local parts = { "Line " .. k.l .. ", column " .. (Buffer.chars(b:line(k.l), k.c) + 1) }
  if #b.carets > 1 then parts[#parts + 1] = #b.carets .. " cursors (Esc for one)" end
  local sel = b:selected_text()
  if sel ~= "" then parts[#parts + 1] = #sel .. " selected" end
  local left = table.concat(parts, "   ·   ")
  ui.draw_text(left, r, theme.fonts.small, c.text_faint, "left", 4)
  local room = r.w - theme.fonts.small:getWidth(left) - 40
  local tip
  local n = ed:number_at(k.l, k.c)
  if n then tip = "Drag the handle above a number to change it"
  elseif ed.complete then tip = "Tab or Enter to choose  ·  Esc to close"
  else
    tip = "Ctrl+Space suggests  ·  Ctrl+F finds  ·  Ctrl+D picks the next match too"
    if theme.fonts.small:getWidth(tip) > room then tip = "Ctrl+Space suggests  ·  Ctrl+F finds" end
  end
  if theme.fonts.small:getWidth(tip) <= room then
    ui.draw_text(tip, r, theme.fonts.small, c.text_faint, "right", 4)
  end
end

function code.draw(r, app)
  if not code.ensure(app) then return end
  local c, m = theme.colors, theme.m
  local inner = rect.inset(r, m.pad)
  local play = require("app.pages.play")

  -- Left: objects (or search). Right: the game. Middle: the code.
  local side = rect.cut_left(inner, math.floor(math.min(250 * theme.zoom, inner.w * 0.22)))
  rect.cut_left(inner, m.gap)
  local show_view = code.preview_shown() and inner.w > 760 * theme.zoom
  local view
  if show_view then
    view = rect.cut_right(inner, math.floor(math.max(280 * theme.zoom, math.min(inner.w * 0.4, 560 * theme.zoom))))
    rect.cut_right(inner, m.gap)
  end

  ui.draw_rect(side, c.panel_header, m.radius)
  local side_inner = rect.inset(side, 8)
  ui.push_clip(side)
  if S.mode == "search" then draw_search(side_inner, app) else draw_objects(side_inner, app) end
  ui.pop_clip()

  if not S.current or not app.project:has_object(S.current) then
    S.current = S.objects[1]
  end
  local name = S.current
  if not name then return end
  local ed = editor_for(app, name)

  -- Header: the name, saved or not, and a few buttons.
  local head = rect.cut_top(inner, m.row)
  rect.cut_top(inner, 6)
  local col = object_color(name)
  if name == "Game" then ui.icon("star", head.x + 10, head.y + head.h / 2, 14, c.sunflower)
  else
    lg.setColor(col)
    lg.rectangle("fill", head.x + 4, head.y + head.h / 2 - 6, 12, 12, 3, 3)
  end
  ui.draw_text(name, rect.new(head.x + 24, head.y, head.w, head.h), theme.fonts.heading, c.text, "left")
  local nw = theme.fonts.heading:getWidth(name)
  local state = S.pending[name] and "Saving…" or "Saved"
  if S.errors[name] then state = "Saved, but it has a mistake" end
  ui.draw_text(state, rect.new(head.x + 36 + nw, head.y + 2, 260, head.h), theme.fonts.small,
    S.errors[name] and c.danger or c.text_faint, "left")
  local bx = rect.copy(head)
  local b1 = rect.cut_right(bx, m.row)
  if ui.icon_button(show_view and "eye" or "eye", { rect = b1, id = "code:view", active = code.preview_shown(),
    tooltip = code.preview_shown() and "Hide the game" or "Show the game beside the code" }) then
    code.toggle_preview()
  end
  rect.cut_right(bx, 4)
  local b2 = rect.cut_right(bx, m.row)
  if ui.icon_button("search", { rect = b2, id = "code:find", tooltip = "Find and replace (Ctrl+F, Ctrl+H)" }) then
    ed:open_find(false)
  end

  local status = rect.cut_bottom(inner, math.floor(22 * theme.zoom))
  rect.cut_bottom(inner, 4)

  if ed.focus_next then
    ed.focus_next = false
    ui.set_focus(ui.id("code:" .. name))
  end
  ed:draw(inner, {
    id = "code:" .. name,
    ctx = S.ctx,
    errors = errors_for(name),
    on_change = function()
      S.pending[name] = 0
      S.checks[name] = 0
      S.search.results = nil
    end,
    on_goto_line = code.goto_line,
    on_open_object = function(obj)
      if obj ~= name and app.project:has_object(obj) then code.open(app, obj) return true end
    end,
    on_toast = function(t) app.toast(t, "success") end,
    on_key = function(ev)
      if ev.key == "f" and ev.shift then code.open_search() end
    end,
  })
  status_line(status, ed)

  if view then
    ui.draw_rect(view, c.panel_header, m.radius)
    play.draw_view(rect.inset(view, 8), app)
  end
  draw_dialogs(app)
end

return code
