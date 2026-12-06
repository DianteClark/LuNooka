-- Home: your games. Make a new one, open, rename, copy or delete.
local ui = require("ui")
local rect = require("ui.rect")
local project = require("core.project")

local theme = ui.theme
local lg = love.graphics

local home = { id = "home", title = "Home", icon = "home" }

local list_cache, list_time = nil, -1
local function projects()
  if not list_cache or ui.time - list_time > 2 then
    list_cache = project.list()
    list_time = ui.time
  end
  return list_cache
end
function home.refresh() list_cache = nil end

-- "just now", "5 minutes ago", "yesterday", "3 days ago"…
function home.time_ago(t)
  local d = os.time() - (t or 0)
  if d < 60 then return "just now" end
  if d < 3600 then local n = math.floor(d / 60) return n .. (n == 1 and " minute ago" or " minutes ago") end
  if d < 86400 then local n = math.floor(d / 3600) return n .. (n == 1 and " hour ago" or " hours ago") end
  if d < 172800 then return "yesterday" end
  if d < 86400 * 30 then return math.floor(d / 86400) .. " days ago" end
  return os.date("%d %b %Y", t)
end

local dialog = {} -- which small dialog is open: { kind, slug, name }

function home.new_game()
  dialog = { kind = "new", name = "", fresh = true }
end

-- A jam: a game made in a set time, on a surprise theme.
function home.new_jam()
  local jam = require("core.jam")
  dialog = { kind = "jam", name = "", length = 1, theme = jam.pick(love.math.random), fresh = true }
end

local function card(app, p, r, i)
  local c, m = theme.colors, theme.m
  local hovered, _, clicked = ui.interact("home:card" .. i, r)
  ui.draw_rect(r, hovered and c.surface_hover or c.surface, m.radius + 2)
  -- A little coloured strip, picked from the name, so games are easy to tell apart.
  local hues = { "coral", "lavender", "mint", "sky", "sunflower", "pink", "teal", "peach" }
  local sum = 0
  for ch in p.name:gmatch(".") do sum = sum + ch:byte() end
  local hue = c[hues[sum % #hues + 1]]
  ui.draw_rect(rect.new(r.x, r.y, 5, r.h), hue, 2)
  local inner = rect.inset(r, m.pad + 6, m.pad, m.pad, m.pad)
  ui.draw_text(p.name, rect.new(inner.x, inner.y, inner.w - 40, 24), theme.fonts.heading, c.text, "left")
  ui.draw_text(p.broken and "This project can't be read" or ("Edited " .. home.time_ago(p.modified)),
    rect.new(inner.x, inner.y + 26, inner.w - 40, 20), theme.fonts.small, p.broken and c.danger or c.text_faint, "left")
  local more = rect.new(r.x + r.w - 40, r.y + 10, 30, 30)
  local more_clicked = ui.icon_button("dots", { rect = more, id = "home:more" .. i, tooltip = "More" })
  if hovered then ui.set_cursor("hand") end
  local items = {
    { label = "Open", run = function() app.open_project(p.slug) end },
    { label = "Rename…", run = function() dialog = { kind = "rename", slug = p.slug, name = p.name, fresh = true } end },
    { label = "Make a copy", run = function()
      local slug, err = project.duplicate(p.slug)
      if slug then app.toast("Made a copy of " .. p.name, "success") else app.toast("Couldn't copy it: " .. tostring(err), "danger") end
      home.refresh()
    end },
    { label = "Show in folder", run = function()
      love.system.openURL("file://" .. love.filesystem.getSaveDirectory() .. "/" .. project.path(p.slug))
    end },
    { separator = true },
    { label = "Delete…", run = function() dialog = { kind = "delete", slug = p.slug, name = p.name } end },
  }
  if more_clicked then ui.open_menu("home:menu" .. i, items, rect.new(more.x, more.y + more.h, 0, 0))
  elseif ui.right_clicked(r, "home:card" .. i) then ui.context_menu(items)
  elseif clicked and not p.broken then app.open_project(p.slug) end
end

function home.draw(r, app)
  local c, m = theme.colors, theme.m
  local list = projects()
  local body = rect.inset(r, m.pad * 3, m.pad * 2)
  local maxw = math.min(body.w, 1100 * theme.zoom)
  body = rect.new(body.x + (body.w - maxw) / 2, body.y, maxw, body.h)

  if #list == 0 then
    -- A friendly first screen.
    local box = rect.center(body, math.min(560 * theme.zoom, body.w), 300 * theme.zoom)
    ui.icon("sparkle", box.x + box.w / 2, box.y + 30 * theme.zoom, 44 * theme.zoom, c.sunflower)
    ui.begin_layout(rect.new(box.x, box.y + 70 * theme.zoom, box.w, box.h))
    ui.label("Let's make a game!", { font = theme.fonts.hero, align = "center" })
    ui.space(4)
    ui.paragraph("LuNooka is a cozy place to make 2D games. Start a new game and it opens, ready to play with.",
      { align = "center" })
    ui.space(m.pad)
    local cols = ui.row({ 1, "220", "150", 1 }, m.row + 10)
    if ui.button("New game", { rect = cols[2], variant = "primary", icon = "plus", font = theme.fonts.heading }) then
      home.new_game()
    end
    if ui.button("Jam", { rect = cols[3], icon = "sparkle", font = theme.fonts.heading,
      tooltip = "Make a game in a set time, on a surprise theme" }) then
      home.new_jam()
    end
    ui.end_layout()
  else
    local head = rect.cut_top(body, 56 * theme.zoom)
    ui.draw_text("Your games", rect.new(head.x, head.y, head.w - 200, head.h), theme.fonts.title, c.text, "left")
    if ui.button("New game", { rect = rect.new(head.x + head.w - 170 * theme.zoom, head.y + (head.h - m.row - 6) / 2,
      170 * theme.zoom, m.row + 6), variant = "primary", icon = "plus", tooltip = "Start a new game (Ctrl+N)" }) then
      home.new_game()
    end
    if ui.button("Jam", { rect = rect.new(head.x + head.w - 290 * theme.zoom, head.y + (head.h - m.row - 6) / 2,
      110 * theme.zoom, m.row + 6), icon = "sparkle", tooltip = "Make a game in a set time, on a surprise theme" }) then
      home.new_jam()
    end
    rect.cut_top(body, m.gap)
    -- Cards in a grid that fits the width.
    local min_w = 300 * theme.zoom
    local per_row = math.max(1, math.floor((body.w + m.pad) / (min_w + m.pad)))
    local card_h = 84 * theme.zoom
    ui.begin_scroll("home", body, { gap = m.pad })
    for i = 1, #list, per_row do
      local weights = {}
      for k = 1, per_row do weights[k] = 1 end
      local cols = rect.columns(ui.next(card_h), weights, m.pad)
      for k = 0, per_row - 1 do
        local p = list[i + k]
        if p then card(app, p, cols[k + 1], i + k) end
      end
    end
    ui.end_scroll()
  end
  home.draw_dialogs(app)
end

function home.draw_dialogs(app)
  local c = theme.colors
  if dialog.kind == "jam" then
    local jam = require("core.jam")
    local c = theme.colors
    local open = ui.modal("new_jam", true, { title = "Start a jam", width = 500, height = 380 }, function(r, close)
      ui.begin_layout(r)
      ui.label("Your theme", { font = theme.fonts.label, color = c.text_muted })
      local row = ui.row({ 1, "120" }, theme.m.row + 12)
      ui.draw_rect(row[1], theme.alpha(c.sunflower, 0.15), theme.m.radius)
      ui.draw_text(dialog.theme, row[1], theme.fonts.title, c.sunflower, "center")
      if ui.button("Another", { rect = row[2], icon = "redo", id = "jam:reroll", tooltip = "A different theme" }) then
        dialog.theme = jam.pick(love.math.random, dialog.theme)
      end
      ui.space(6)
      ui.label("How long", { font = theme.fonts.label, color = c.text_muted })
      local lr = ui.row({ 1, 1, 1 })
      for i, l in ipairs(jam.LENGTHS) do
        if ui.button(l.label:gsub(" %(.*%)", ""), { rect = lr[i], id = "jam:len" .. i,
          variant = dialog.length == i and "primary" or "default", tooltip = l.label }) then dialog.length = i end
      end
      ui.space(6)
      if dialog.fresh then ui.set_focus(ui.id("name")) dialog.fresh = false end
      local name, _, submitted = ui.text_input("name", dialog.name, { placeholder = "A name (you can change it later)", max_len = 40 })
      dialog.name = name
      ui.paragraph("A clock and your theme sit at the top while you make. Done is better than perfect: have fun!",
        { color = c.text_faint, font = theme.fonts.small })
      ui.space(4)
      local cols = ui.row({ 1, "110", "140" })
      if ui.button("Cancel", { rect = cols[2], id = "jam:cancel" }) then close() dialog = {} end
      if ui.button("Start!", { rect = cols[3], variant = "primary", icon = "play", id = "jam:go" }) or submitted then
        close()
        local d = dialog
        dialog = {}
        local n = d.name:match("^%s*(.-)%s*$")
        if n == "" then n = d.theme end
        app.new_project(n, { jam = jam.new(d.theme, jam.LENGTHS[d.length].seconds) })
      end
      ui.end_layout()
    end)
    if not open then dialog = {} end
  elseif dialog.kind == "new" then
    local open = ui.modal("new_game", true, { title = "New game", width = 440, height = 190 }, function(r, close)
      ui.begin_layout(r)
      if dialog.fresh then ui.set_focus(ui.id("name")) dialog.fresh = false end
      local name, _, submitted = ui.text_input("name", dialog.name, { placeholder = "What's it called? e.g. Fruit Drop",
        max_len = 40 })
      dialog.name = name
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "150" })
      if ui.button("Cancel", { rect = cols[2], variant = "ghost" }) then close() end
      if ui.button("Make it", { rect = cols[3], variant = "primary" }) or submitted then
        close()
        app.new_project(name)
      end
      ui.end_layout()
    end)
    if not open then dialog = {} end
  elseif dialog.kind == "rename" then
    local open = ui.modal("rename_game", true, { title = "Rename", width = 440, height = 190 }, function(r, close)
      ui.begin_layout(r)
      if dialog.fresh then ui.set_focus(ui.id("name")) dialog.fresh = false end
      local name, _, submitted = ui.text_input("name", dialog.name, { max_len = 40, select_on_focus = true })
      dialog.name = name
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "150" })
      if ui.button("Cancel", { rect = cols[2], variant = "ghost" }) then close() end
      if (ui.button("Rename", { rect = cols[3], variant = "primary" }) or submitted) and name:match("%S") then
        close()
        app.rename_project(dialog.slug, name)
        home.refresh()
      end
      ui.end_layout()
    end)
    if not open then dialog = {} end
  elseif dialog.kind == "delete" then
    local open = ui.modal("delete_game", true, { title = "Delete " .. dialog.name .. "?", width = 460, height = 200 },
      function(r, close)
        ui.begin_layout(r)
        ui.paragraph("This removes the game and all its files from your computer. It can't be undone.",
          { color = c.text_muted })
        ui.space(theme.m.pad)
        local cols = ui.row({ 1, "110", "150" })
        if ui.button("Keep it", { rect = cols[2], variant = "ghost" }) then close() end
        if ui.button("Delete", { rect = cols[3], variant = "danger" }) then
          close()
          app.delete_project(dialog.slug)
          home.refresh()
        end
        ui.end_layout()
      end)
    if not open then dialog = {} end
  end
end

return home
