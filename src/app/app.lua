-- The editor's shell: top bar with menus, the page tabs, the status bar,
-- and the dialogs that belong to the whole app (settings, the command
-- palette, "save before closing?").
local ui = require("ui")
local rect = require("ui.rect")
local commands = require("app.commands")
local window = require("app.window")
local toast = require("app.toast")
local settings = require("util.settings")
local project = require("core.project")
local info = require("version")

local theme = ui.theme
local lg = love.graphics

local app = {
  page = "home",
  project = nil,
  palette = nil,      -- { query, index } while the command palette is open
  settings_open = false,
  about_open = false,
  pending = nil,      -- { text, after } waiting on "save changes?"
}

local pages = {
  home = require("app.pages.home"),
  play = require("app.pages.play"),
  code = require("app.pages.code"),
  art = require("app.pages.art"),
  map = require("app.pages.map"),
  sound = require("app.pages.sound"),
  share = require("app.pages.share"),
}
app.pages = pages
app.page_order = { "play", "code", "art", "map", "sound", "share" }

-- ------------------------------------------------------------ projects ---

function app.toast(text, kind) toast.show(text, kind) end

local function set_title()
  local t = info.name
  if app.project then
    t = app.project.data.name .. (app.project:is_dirty() and " •" or "") .. " — " .. info.name
  end
  if t ~= app.title then
    app.title = t
    love.window.setTitle(t)
  end
end

-- Runs `after` once the current project's changes are saved or let go.
-- (Code saves itself, so it's just saved now.)
local function settle(after)
  if app.project then
    pages.code.save_all(app)
    pages.art.save_all(app)
    pages.map.save_all(app)
    pages.sound.save_all(app)
  end
  if app.project and app.project:is_dirty() then
    app.pending = { after = after }
  else
    after()
  end
end
app.settle = settle

function app.open_project(slug)
  settle(function()
    local p, err = project.open(slug)
    if not p then
      app.toast("Couldn't open it: " .. tostring(err), "danger")
      return
    end
    app.project = p
    settings.set("last_project", slug)
    app.page = settings.get("last_page") or "play"
    if not pages[app.page] or app.page == "home" then app.page = "play" end
  end)
end

function app.new_project(name, extra)
  settle(function()
    local p, err = project.create(name)
    if not p then
      app.toast("Couldn't make it: " .. tostring(err), "danger")
      return
    end
    if extra and extra.jam then
      p.data.jam = extra.jam
      p:save()
    end
    app.project = p
    settings.set("last_project", p.slug)
    app.page = "play"
    pages.home.refresh()
    app.toast("Made " .. p.data.name .. ". Have fun!", "success")
  end)
end

function app.save()
  local p = app.project
  if not p then return false end
  pages.code.save_all(app)
  pages.art.save_all(app)
  pages.map.save_all(app)
  pages.sound.save_all(app)
  local ok, err = p:save()
  if ok then app.toast("Saved", "success")
  else app.toast("Couldn't save: " .. tostring(err), "danger") end
  return ok
end

function app.close_project()
  settle(function()
    app.project = nil
    app.page = "home"
    settings.set("last_project", nil)
    pages.home.refresh()
  end)
end

function app.rename_project(slug, name)
  if app.project and app.project.slug == slug then
    app.project:rename(name)
    app.project:save()
    return
  end
  local p = project.open(slug)
  if p then
    p:rename(name)
    p:save()
  end
end

function app.delete_project(slug)
  if app.project and app.project.slug == slug then
    app.project = nil
    app.page = "home"
  end
  if project.delete(slug) then app.toast("Deleted", "info") end
end

function app.go(page)
  if not pages[page] then return end
  if page ~= "home" and not app.project then
    app.toast("Open or make a game first", "warning")
    return
  end
  if app.page ~= page then ui.focus = nil end -- the keyboard goes with you
  app.page = page
  if page ~= "home" then settings.set("last_page", page) end
end

-- ------------------------------------------------------------ commands ---

local function has_project() return app.project ~= nil end

local function zoom_by(d)
  local z = math.floor((theme.zoom + d) * 10 + 0.5) / 10
  theme.apply(theme.name, z)
  settings.set("zoom", theme.zoom)
end

local function register_commands()
  local add = commands.add
  add({ id = "file.new", group = "File", label = "New game…", keys = "ctrl+n", run = function()
    app.page = "home"
    pages.home.new_game()
  end })
  add({ id = "file.home", group = "File", label = "Your games", keys = "ctrl+o", run = function() app.page = "home" end })
  add({ id = "file.save", group = "File", label = "Save", keys = "ctrl+s", enabled = has_project, run = app.save })
  add({ id = "file.close", group = "File", label = "Close game", keys = "ctrl+w", enabled = has_project, run = app.close_project })
  add({ id = "file.folder", group = "File", label = "Show game folder", enabled = has_project, run = function()
    love.system.openURL("file://" .. app.project:disk_path())
  end })
  add({ id = "share.love", group = "Share", label = "Make a play file (.love)", enabled = has_project,
    run = function() pages.share.make_love(app) end })
  add({ id = "share.cartridge", group = "Share", label = "Make a cartridge to remix", enabled = has_project,
    run = function() pages.share.make_cartridge(app) end })
  add({ id = "share.gif", group = "Share", label = "Make a GIF of the last few seconds", enabled = has_project,
    run = function() pages.share.make_gif(app, 2) end })
  add({ id = "share.picture", group = "Share", label = "Take a picture of the game", enabled = has_project,
    run = function() pages.share.screenshot(app) end })
  add({ id = "share.folder", group = "Share", label = "Show the shared files", enabled = has_project,
    run = function() pages.share.show_folder(app) end })
  add({ id = "file.quit", group = "File", label = "Quit", keys = "ctrl+q", run = function() love.event.quit() end })

  add({ id = "edit.undo", group = "Edit", label = "Undo", keys = "ctrl+z",
    enabled = function() return app.page == "code" or app.page == "art" or app.page == "map" or (app.project and app.project.history:can_undo()) end,
    run = function()
      if app.page == "code" then pages.code.undo() return end
      if app.page == "art" then pages.art.undo(app) return end
      if app.page == "map" then pages.map.undo(app) return end
      local label = app.project.history:undo()
      if label then app.toast("Undid " .. label:lower(), "info") end
    end })
  add({ id = "edit.redo", group = "Edit", label = "Redo", keys = "ctrl+y",
    enabled = function() return app.page == "code" or app.page == "art" or app.page == "map" or (app.project and app.project.history:can_redo()) end,
    run = function()
      if app.page == "code" then pages.code.redo() return end
      if app.page == "art" then pages.art.redo(app) return end
      if app.page == "map" then pages.map.redo(app) return end
      local label = app.project.history:redo()
      if label then app.toast("Redid " .. label:lower(), "info") end
    end })
  add({ id = "edit.redo2", keys = "ctrl+shift+z", hidden = true, run = function() commands.run("edit.redo") end })
  add({ id = "edit.palette", group = "Edit", label = "Find any action…", keys = "ctrl+shift+p", run = function()
    app.palette = { query = "", index = 1, fresh = true }
  end })
  add({ id = "edit.palette2", keys = "f1", hidden = true, run = function() commands.run("edit.palette") end })
  add({ id = "edit.settings", group = "Edit", label = "Settings…", keys = "ctrl+,", run = function() app.settings_open = true end })

  for i, id in ipairs(app.page_order) do
    local p = pages[id]
    add({ id = "go." .. id, group = "Go to", label = p.title, keys = "ctrl+" .. i, enabled = has_project,
      run = function() app.go(id) end })
  end
  add({ id = "go.home", group = "Go to", label = "Home", keys = "ctrl+0", run = function() app.go("home") end })

  add({ id = "view.fullscreen", group = "View", label = "Fullscreen", keys = "f11", run = window.toggle_fullscreen,
    checked = window.is_fullscreen })
  add({ id = "view.fullscreen2", keys = "alt+return", hidden = true, run = window.toggle_fullscreen })
  add({ id = "view.bigger", group = "View", label = "Bigger interface", keys = "ctrl+=", run = function() zoom_by(0.1) end })
  add({ id = "view.smaller", group = "View", label = "Smaller interface", keys = "ctrl+-", run = function() zoom_by(-0.1) end })
  add({ id = "view.normal", group = "View", label = "Normal size", run = function()
    theme.apply(theme.name, 1)
    settings.set("zoom", 1)
  end })
  for _, name in ipairs(theme.order) do
    add({ id = "view.theme." .. name, group = "View", label = theme.palettes[name].name .. " theme",
      checked = function() return theme.name == name end,
      run = function()
        theme.apply(name, theme.zoom)
        settings.set("theme", name)
      end })
  end

  local function on_code() return app.project ~= nil and app.page == "code" end
  add({ id = "code.new", group = "Code", label = "New object…", enabled = has_project, run = function()
    app.go("code")
    pages.code.new_object()
  end })
  add({ id = "code.find", group = "Code", label = "Find and replace", keys = "ctrl+f", enabled = on_code,
    run = function() pages.code.open_find(false) end })
  add({ id = "code.replace", keys = "ctrl+h", hidden = true, enabled = on_code, run = function() pages.code.open_find(true) end })
  add({ id = "code.search", group = "Code", label = "Search every object", keys = "ctrl+shift+f", enabled = has_project,
    run = function() app.go("code") pages.code.open_search() end })
  add({ id = "code.line", group = "Code", label = "Go to line…", keys = "ctrl+g", enabled = on_code,
    run = function() pages.code.goto_line() end })
  add({ id = "code.view", group = "Code", label = "Show the game beside the code", enabled = has_project,
    checked = function() return pages.code.preview_shown() end, run = function() pages.code.toggle_preview() end })
  add({ id = "code.bigger", group = "Code", label = "Bigger code", enabled = has_project, run = function()
    settings.set("code_size", math.min(28, (settings.get("code_size") or 15) + 1))
  end })
  add({ id = "code.smaller", group = "Code", label = "Smaller code", enabled = has_project, run = function()
    settings.set("code_size", math.max(10, (settings.get("code_size") or 15) - 1))
  end })

  local function on_art() return app.project ~= nil and app.page == "art" end
  add({ id = "art.new", group = "Art", label = "New sprite…", enabled = has_project, run = function()
    app.go("art")
    pages.art.new_sprite()
  end })
  for _, t in ipairs(pages.art.TOOLS) do
    add({ id = "art.tool." .. t.id, group = "Art", label = t.label .. " tool", keys = t.key, enabled = on_art,
      run = function() pages.art.set_tool(t.id) end })
  end
  add({ id = "art.swap", group = "Art", label = "Swap the two colours", keys = "x", enabled = on_art, run = pages.art.swap_colors })
  add({ id = "art.prev", group = "Art", label = "Frame before", keys = ",", enabled = on_art, run = function() pages.art.step_frame(app, -1) end })
  add({ id = "art.next", group = "Art", label = "Frame after", keys = ".", enabled = on_art, run = function() pages.art.step_frame(app, 1) end })
  add({ id = "art.play", group = "Art", label = "Play the animation", keys = "return", enabled = on_art, run = pages.art.toggle_play })
  add({ id = "art.zoomin", group = "Art", label = "Zoom in", keys = "=", enabled = on_art, run = function() pages.art.zoom_by(1) end })
  add({ id = "art.zoomout", group = "Art", label = "Zoom out", keys = "-", enabled = on_art, run = function() pages.art.zoom_by(-1) end })
  for _, t in ipairs({ { "mirror", "Mirror drawing", "shift+m" }, { "grid", "Pixel grid", "shift+g" }, { "onion", "Onion skin", "shift+o" } }) do
    add({ id = "art." .. t[1], group = "Art", label = t[2], keys = t[3], enabled = on_art,
      checked = function() return pages.art.is_on(t[1]) end, run = function() pages.art.toggle(t[1]) end })
  end

  local function on_map() return app.project ~= nil and app.page == "map" end
  add({ id = "map.new", group = "Map", label = "New map…", enabled = has_project, run = function()
    app.go("map")
    pages.map.new_map()
  end })
  for _, t in ipairs(pages.map.TOOLS) do
    add({ id = "map.tool." .. t.id, group = "Map", label = t.label .. " tool", keys = t.key, enabled = on_map,
      run = function() pages.map.set_tool(t.id) end })
  end
  add({ id = "map.behind", group = "Map", label = "Paint the Behind layer", keys = "1", enabled = on_map,
    run = function() pages.map.set_layer(1) end })
  add({ id = "map.ground", group = "Map", label = "Paint the Ground layer", keys = "2", enabled = on_map,
    run = function() pages.map.set_layer(2) end })
  add({ id = "map.remove", group = "Map", label = "Remove the chosen thing", keys = "delete", enabled = on_map,
    run = function() pages.map.delete_selected(app) end })
  add({ id = "map.remove2", keys = "backspace", hidden = true, enabled = on_map, run = function() pages.map.delete_selected(app) end })
  add({ id = "map.grid", group = "Map", label = "Tile grid", enabled = on_map,
    checked = function() return pages.map.is_on("grid") end, run = function() pages.map.toggle("grid") end })
  add({ id = "map.screen", group = "Map", label = "Show the screen size", enabled = on_map,
    checked = function() return pages.map.is_on("screen") end, run = function() pages.map.toggle("screen") end })
  add({ id = "map.heat", group = "Map", label = "Playtest heat", enabled = on_map,
    checked = function() return pages.map.is_on("heat") end, run = function() pages.map.toggle("heat") end })
  add({ id = "map.zoomin", group = "Map", label = "Zoom in", keys = "=", enabled = on_map, run = function() pages.map.zoom_by(1) end })
  add({ id = "map.zoomout", group = "Map", label = "Zoom out", keys = "-", enabled = on_map, run = function() pages.map.zoom_by(-1) end })

  local function on_sound() return app.project ~= nil and app.page == "sound" end
  add({ id = "sound.effect", group = "Sound", label = "New sound effect…", enabled = has_project, run = function()
    app.go("sound")
    pages.sound.new_sound("effect")
  end })
  add({ id = "sound.song", group = "Sound", label = "New song…", enabled = has_project, run = function()
    app.go("sound")
    pages.sound.new_sound("song")
  end })
  add({ id = "sound.play", group = "Sound", label = "Play the sound or song", keys = "space", enabled = on_sound,
    run = function() pages.sound.play(app) end })

  add({ id = "game.restart", group = "Game", label = "Restart the game", keys = "f5", enabled = has_project,
    run = function()
      if app.page ~= "play" then app.go("play") else pages.play.restart(app) end
    end })
  add({ id = "game.pause", group = "Game", label = "Pause or resume", keys = "f6", enabled = has_project,
    checked = function() return app.project ~= nil and not pages.play.is_running() end,
    run = function() app.go("play") pages.play.toggle_pause() end })
  add({ id = "game.step", group = "Game", label = "Go forward one frame", keys = "f7", enabled = has_project,
    run = function() app.go("play") pages.play.step_once() end })
  add({ id = "game.tests", group = "Game", label = "Run the tests", keys = "f8", enabled = has_project,
    run = function() app.go("play") pages.play.run_tests(app) end })
  add({ id = "game.back", group = "Game", label = "Rewind a moment", keys = "[", enabled = has_project,
    run = function() app.go("play") pages.play.step_back(5) end })
  add({ id = "game.forward", group = "Game", label = "Forward a moment", keys = "]", enabled = has_project,
    run = function() app.go("play") pages.play.step_forward(5) end })
  add({ id = "game.mute", group = "Game", label = "Game sound", enabled = has_project,
    checked = function() return not pages.play.is_muted() end,
    run = function() pages.play.toggle_mute() end })

  add({ id = "help.about", group = "Help", label = "About LuNooka", run = function() app.about_open = true end })
  add({ id = "help.website", group = "Help", label = "LuNooka on GitHub", run = function()
    love.system.openURL("https://github.com/" .. info.repo)
  end })
  add({ id = "help.bug", group = "Help", label = "Report a problem", run = function()
    love.system.openURL("https://github.com/" .. info.repo .. "/issues/new")
  end })
end

local function item(id)
  local c = commands.get(id)
  return { label = c.label, shortcut = commands.key_text(c.keys), enabled = commands.enabled(id),
    checked = c.checked and c.checked() or nil, run = function() commands.run(id) end }
end

local function menus()
  local themes = {}
  for _, name in ipairs(theme.order) do themes[#themes + 1] = item("view.theme." .. name) end
  local view = { item("view.fullscreen"), { separator = true }, item("view.bigger"), item("view.smaller"),
    item("view.normal"), { separator = true } }
  for _, t in ipairs(themes) do view[#view + 1] = t end
  return {
    { "File", { item("file.new"), item("file.home"), item("file.save"), { separator = true }, item("file.folder"),
      item("file.close"), { separator = true }, item("share.love"), item("share.cartridge"), item("share.gif"),
      item("share.folder"), { separator = true }, item("file.quit") } },
    { "Edit", { item("edit.undo"), item("edit.redo"), { separator = true }, item("edit.palette"), item("edit.settings") } },
    { "View", view },
    { "Code", { item("code.new"), { separator = true }, item("code.find"), item("code.search"), item("code.line"),
      { separator = true }, item("code.view"), item("code.bigger"), item("code.smaller") } },
    { "Art", { item("art.new"), { separator = true }, item("art.tool.pencil"), item("art.tool.eraser"), item("art.tool.fill"),
      item("art.tool.picker"), item("art.tool.hitbox"), { separator = true }, item("art.mirror"), item("art.grid"),
      item("art.onion"), { separator = true }, item("art.play"), item("art.prev"), item("art.next") } },
    { "Map", { item("map.new"), { separator = true }, item("map.tool.paint"), item("map.tool.fill"), item("map.tool.box"),
      item("map.tool.place"), item("map.tool.select"), { separator = true }, item("map.behind"), item("map.ground"),
      { separator = true }, item("map.grid"), item("map.screen"), item("map.heat") } },
    { "Sound", { item("sound.effect"), item("sound.song"), { separator = true }, item("sound.play") } },
    { "Game", { item("game.restart"), item("game.pause"), item("game.step"), item("game.back"), item("game.forward"), { separator = true }, item("game.tests"), { separator = true }, item("game.mute") } },
    { "Help", { item("help.about"), item("help.website"), item("help.bug") } },
  }
end

-- ------------------------------------------------------------ drawing ---

local function logo(cx, cy, size)
  local c = theme.colors
  lg.setColor(theme.alpha(c.sunflower, 0.16))
  lg.circle("fill", cx, cy, size * 0.62, 32)
  lg.setColor(c.sunflower)
  lg.circle("fill", cx, cy, size * 0.36, 32)
  lg.setColor(c.window)
  lg.circle("fill", cx + size * 0.17, cy - size * 0.12, size * 0.3, 32)
end

local function top_bar(r)
  local c, m = theme.colors, theme.m
  ui.draw_rect(r, c.window)
  local inner = rect.inset(r, m.pad, 0)
  local brand = rect.cut_left(inner, 130 * theme.zoom)
  logo(brand.x + 16, brand.y + brand.h / 2, 26 * theme.zoom)
  ui.draw_text("LuNooka", rect.new(brand.x + 36 * theme.zoom, brand.y, brand.w, brand.h), theme.fonts.heading, c.text, "left")
  -- Menus
  local f = theme.fonts.body
  for _, menu in ipairs(menus()) do
    local w = f:getWidth(menu[1]) + m.pad * 2
    local mr = rect.new(inner.x, inner.y + (inner.h - m.row) / 2, w, m.row)
    inner.x, inner.w = inner.x + w + 2, inner.w - w - 2
    local id = "menubar:" .. menu[1]
    local open = ui.menu_open(id)
    local hovered, pressed = ui.interact(id, mr)
    if open or hovered then ui.draw_rect(mr, open and c.surface_active or c.surface_hover, m.radius - 2) end
    ui.draw_text(menu[1], mr, f, (open or hovered) and c.text or c.text_muted, "center")
    if pressed then
      if open then ui.close_menu() else ui.open_menu(id, menu[2], rect.new(mr.x, mr.y + mr.h + 4, 0, 0)) end
    elseif hovered and ui.menu_open() and not open and ui.menu_open() then
      -- Sliding across the bar switches menus, like a desktop app.
      local any = false
      for _, other in ipairs(menus()) do if ui.menu_open("menubar:" .. other[1]) then any = true end end
      if any then ui.open_menu(id, menu[2], rect.new(mr.x, mr.y + mr.h + 4, 0, 0)) end
    end
  end
  -- Right side: the game's name and Play.
  if app.project then
    local play = rect.cut_right(inner, 116 * theme.zoom)
    local pr = rect.new(play.x, play.y + (play.h - m.row - 4) / 2, play.w, m.row + 4)
    if ui.button("Play", { rect = pr, variant = "primary", icon = "play", id = "top:play",
      tooltip = "Play your game (F5)" }) then
      if app.page == "play" then pages.play.restart(app) else app.go("play") end
    end
    rect.cut_right(inner, m.pad)
    -- The jam clock and theme.
    local jm = app.project.data.jam
    local left = jm and not jm.done and require("core.jam").left(jm)
    if left then
      local jtext = jm.theme .. "   " .. require("core.jam").clock(left)
      local jf = theme.fonts.label
      local jw = jf:getWidth(jtext) + 34
      local jr = rect.cut_right(inner, jw)
      rect.cut_right(inner, m.pad)
      local pill = rect.new(jr.x, jr.y + (jr.h - m.row) / 2, jr.w, m.row)
      ui.draw_rect(pill, theme.alpha(left < 600 and c.coral or c.sunflower, 0.18), pill.h / 2)
      ui.icon("sparkle", pill.x + 14, pill.y + pill.h / 2, 13, left < 600 and c.coral or c.sunflower)
      ui.draw_text(jtext, rect.new(pill.x + 26, pill.y, pill.w - 30, pill.h), jf, c.text, "left")
      ui.interact("top:jam", pill)
      ui.tooltip("Jam: make a game about \"" .. jm.theme .. "\" before the clock runs out")
      if left == 0 and not app.jam_done_shown then app.jam_done_shown = app.project.slug end
    end
    local dirty = app.project:is_dirty()
    local name = app.project.data.name
    local nf = theme.fonts.label
    local nr = rect.cut_right(inner, math.min(inner.w, nf:getWidth(name) + 30))
    ui.draw_text(name, rect.new(nr.x, nr.y, nr.w - 16, nr.h), nf, c.text, "right")
    if dirty then
      lg.setColor(c.sunflower)
      lg.circle("fill", nr.x + nr.w - 6, nr.y + nr.h / 2, 3.5, 16)
      ui.interact("top:dirty", rect.new(nr.x + nr.w - 14, nr.y + nr.h / 2 - 8, 16, 16))
      ui.tooltip("Unsaved changes (Ctrl+S saves)")
    end
  end
end

local function page_tabs(r)
  local c, m = theme.colors, theme.m
  ui.draw_rect(r, c.window)
  local x = r.x + m.pad
  local f = theme.fonts.label
  local tabs = { "home" }
  if app.project then for _, id in ipairs(app.page_order) do tabs[#tabs + 1] = id end end
  for i, id in ipairs(tabs) do
    local p = pages[id]
    local label = id == "home" and "" or p.title
    local w = id == "home" and (m.row + 6) or (f:getWidth(label) + m.pad * 2 + 24 * theme.zoom)
    local tr = rect.new(x, r.y + 4, w, r.h - 8)
    local active = app.page == id
    local hovered, _, clicked = ui.interact("tab:" .. id, tr)
    local col = theme.page_color(id)
    if active then ui.draw_rect(tr, theme.alpha(col, 0.16), m.radius)
    elseif hovered then ui.draw_rect(tr, c.surface_hover, m.radius) end
    if active then ui.draw_rect(rect.new(tr.x + m.pad * 0.75, tr.y + tr.h - 3, tr.w - m.pad * 1.5, 3), col, 1.5) end
    local icol = (active or hovered) and col or theme.alpha(col, 0.7)
    if id == "home" then
      ui.icon("home", tr.x + tr.w / 2, tr.y + tr.h / 2, 16 * theme.zoom, active and col or c.text_muted)
      ui.tooltip("Your games (Ctrl+0)")
    else
      ui.icon(p.icon, tr.x + m.pad + 7 * theme.zoom, tr.y + tr.h / 2, 15 * theme.zoom, icol)
      ui.draw_text(label, rect.new(tr.x + m.pad + 18 * theme.zoom, tr.y, tr.w, tr.h), f,
        active and c.text or (hovered and c.text or c.text_muted), "left")
      ui.tooltip(p.title .. " (Ctrl+" .. (i - 1) .. ")")
    end
    if hovered then ui.set_cursor("hand") end
    if clicked then app.go(id) end
    x = x + w + 4
  end
end

local function status_bar(r)
  local c, m = theme.colors, theme.m
  ui.draw_rect(r, c.window)
  local f = theme.fonts.small
  local left
  if app.project then
    left = app.project:is_dirty() and "Unsaved changes" or "All saved"
  else
    left = "No game open"
  end
  ui.draw_text(left, rect.new(r.x + m.pad, r.y, r.w / 2, r.h), f, c.text_faint, "left")
  local right = info.name .. " " .. info.version
  if theme.zoom ~= 1 then right = math.floor(theme.zoom * 100 + 0.5) .. "%   ·   " .. right end
  ui.draw_text(right, rect.new(r.x, r.y, r.w - m.pad, r.h), f, c.text_faint, "right")
end

-- The command palette: type to find any action.
local function draw_palette()
  local pal = app.palette
  if not pal then return end
  local results = commands.search(pal.query)
  local shown = math.min(#results, 10)
  pal.index = math.max(1, math.min(pal.index, math.max(1, shown)))
  local open = ui.modal("palette", true, { width = 560, height = 100 + math.max(1, shown) * 34, closable = false },
    function(r, close)
      local c, m = theme.colors, theme.m
      ui.begin_layout(r, { gap = 4 })
      if pal.fresh then ui.set_focus(ui.id("q")) pal.fresh = false end
      local q, _, submitted = ui.text_input("q", pal.query, { placeholder = "Type what you want to do…", max_len = 60 })
      if q ~= pal.query then pal.query, pal.index = q, 1 end
      ui.space(4)
      for i = 1, shown do
        local cmd = results[i]
        local row = ui.next(30 * theme.zoom)
        local hovered, _, clicked = ui.interact(ui.id("r" .. i), row)
        if hovered then pal.index = i end
        if i == pal.index then ui.draw_rect(row, c.surface_hover, m.radius - 2) end
        local enabled = commands.enabled(cmd.id)
        local label = (cmd.group and (cmd.group .. ": ") or "") .. cmd.label
        ui.draw_text(label, rect.new(row.x + m.pad, row.y, row.w - 150, row.h), theme.fonts.body,
          enabled and c.text or c.text_faint, "left")
        if cmd.keys then
          ui.draw_text(commands.key_text(cmd.keys), rect.new(row.x, row.y, row.w - m.pad, row.h), theme.fonts.small,
            c.text_faint, "right")
        end
        if clicked then close() app.palette = nil commands.run(cmd.id) end
      end
      if shown == 0 then ui.label("Nothing matches that. Try other words.", { font = theme.fonts.body, color = c.text_faint }) end
      ui.end_layout()
      for _, k in ipairs(ui.input.keys) do
        if k.key == "down" then pal.index = pal.index % math.max(1, shown) + 1
        elseif k.key == "up" then pal.index = (pal.index - 2) % math.max(1, shown) + 1
        elseif k.key == "escape" then close() end
      end
      if submitted and results[pal.index] then
        close()
        app.palette = nil
        commands.run(results[pal.index].id)
      end
    end)
  if not open then app.palette = nil end
end

local function draw_settings()
  app.settings_open = ui.modal("settings", app.settings_open, { title = "Settings", width = 480, height = 220 },
    function(r)
      ui.begin_layout(r)
      local names = {}
      local current = 1
      for i, name in ipairs(theme.order) do
        names[i] = theme.palettes[name].name
        if name == theme.name then current = i end
      end
      local pick, changed = ui.dropdown("theme", current, names, { label = "Theme" })
      if changed then commands.run("view.theme." .. theme.order[pick]) end
      local z, zchanged = ui.slider("zoom", theme.zoom, { label = "Interface size", min = 0.8, max = 1.5, step = 0.1,
        format = function(v) return math.floor(v * 100 + 0.5) .. "%" end })
      if zchanged then
        theme.apply(theme.name, z)
        settings.set("zoom", theme.zoom)
      end
      local fs, fchanged = ui.toggle("Fullscreen (F11)", window.is_fullscreen())
      if fchanged and fs ~= window.is_fullscreen() then window.toggle_fullscreen() end
      ui.end_layout()
    end)
end

local function draw_about()
  app.about_open = ui.modal("about", app.about_open, { width = 420, height = 280 }, function(r)
    local c = theme.colors
    logo(r.x + r.w / 2, r.y + 34 * theme.zoom, 64 * theme.zoom)
    ui.begin_layout(rect.new(r.x, r.y + 78 * theme.zoom, r.w, r.h))
    ui.label(info.name, { font = theme.fonts.title, align = "center" })
    ui.label("Version " .. info.version, { font = theme.fonts.body, color = c.text_muted, align = "center" })
    ui.space(6)
    ui.paragraph("A cozy, code-first game maker. Made with LÖVE. Fonts: Inter, JetBrains Mono and Silkscreen.",
      { align = "center", font = theme.fonts.small })
    ui.end_layout()
  end)
end

-- The jam's time is up: well done!
local function draw_jam_done()
  if not (app.project and app.jam_done_shown == app.project.slug) then return end
  local jm = app.project.data.jam
  local open = ui.modal("jam_done", true, { title = "Time's up!", width = 460, height = 230 }, function(r, close)
    ui.begin_layout(r)
    ui.paragraph("You made a game about \"" .. (jm and jm.theme or "") .. "\". Whatever state it's in, that's something to be proud of.")
    ui.space(theme.m.pad)
    local cols = ui.row({ 1, "130", "130" })
    local function finish()
      close()
      app.jam_done_shown = nil
      if jm then jm.done = true app.project:save() end
    end
    if ui.button("Keep going", { rect = cols[2], id = "jam:keep" }) then finish() end
    if ui.button("Share it", { rect = cols[3], variant = "primary", icon = "share", id = "jam:share" }) then
      finish()
      app.go("share")
    end
    ui.end_layout()
  end)
  if not open and app.jam_done_shown then
    app.jam_done_shown = nil
    if jm then jm.done = true app.project:save() end
  end
end

-- "You have unsaved changes": Save, Don't save, Cancel.
local function draw_pending()
  local pend = app.pending
  if not pend then return end
  local open = ui.modal("unsaved", true, { title = "Save your changes?", width = 460, height = 200 }, function(r, close)
    ui.begin_layout(r)
    ui.paragraph((app.project and app.project.data.name or "This game") .. " has changes that aren't saved yet.")
    ui.space(theme.m.pad)
    local cols = ui.row({ 1, "120", "110", "110" })
    if ui.button("Don't save", { rect = cols[2], variant = "ghost" }) then
      close()
      app.project.history:mark_saved()
      app.pending = nil
      pend.after()
    end
    if ui.button("Cancel", { rect = cols[3] }) then close() app.pending = nil end
    if ui.button("Save", { rect = cols[4], variant = "primary" }) then
      close()
      app.pending = nil
      if app.save() then pend.after() end
    end
    ui.end_layout()
  end)
  if not open then app.pending = nil end
end

-- ------------------------------------------------------------ callbacks ---

function app.load()
  window.open() -- first: fonts need the window (and its pixel density)
  theme.apply(settings.get("theme"), settings.get("zoom"))
  love.keyboard.setKeyRepeat(true)
  register_commands()
  -- Open the last game, if it's still there.
  local last = settings.get("last_project")
  if last and love.filesystem.getInfo(project.path(last, "project.lua")) then
    local p = project.open(last)
    if p then
      app.project = p
      local pg = settings.get("last_page")
      app.page = pages[pg] and pg ~= "home" and pg or "play"
    end
  end
end

local settings_timer = 0
function app.update(dt)
  toast.update(dt)
  pages.code.update(dt, app)
  pages.art.update(dt, app)
  pages.map.update(dt, app)
  pages.sound.update(dt, app)
  if app.project then pages.share.update(dt, app) end
  pages.play.update(dt, app)
  settings_timer = settings_timer + dt
  if settings_timer > 2 then
    settings_timer = 0
    settings.save()
  end
  set_title()
end

function app.draw()
  local w, h = lg.getDimensions()
  local c, m = theme.colors, theme.m
  ui.begin_frame(love.timer.getDelta())
  lg.clear(c.window)
  local screen = rect.new(0, 0, w, h)
  top_bar(rect.cut_top(screen, m.top_bar))
  page_tabs(rect.cut_top(screen, math.floor(m.row * 1.35)))
  local status = rect.cut_bottom(screen, m.status_bar)
  status_bar(status)
  local body = rect.inset(screen, m.gap, 2, m.gap, 0)
  ui.draw_rect(body, c.panel, m.radius + 2)
  local page = pages[app.page] or pages.home
  ui.push_clip(body)
  page.draw(body, app)
  ui.pop_clip()
  draw_settings()
  draw_about()
  draw_palette()
  draw_pending()
  draw_jam_done()
  ui.menus_frame()
  ui.overlay(function() toast.draw(ui, status.y - m.gap) end)
  ui.end_frame()
end

local is_mac = love.system.getOS() == "OS X"

-- Keys typed into a text box stay there, except these app-wide ones.
local function global_while_typing(ev)
  if ev.key:match("^f%d+$") then return true end
  if ev.alt and ev.key == "return" then return true end
  return ev.ctrl and (ev.key == "s" or ev.key == "q" or ev.key == "n" or ev.key == "o" or ev.key == "w"
    or ev.key == "," or ev.key == "=" or ev.key == "-" or ev.key:match("^%d$") or (ev.shift and ev.key == "p"))
end

function app.keypressed(key)
  local ev = {
    key = key,
    ctrl = love.keyboard.isDown("lctrl", "rctrl") or (is_mac and love.keyboard.isDown("lgui", "rgui")),
    shift = love.keyboard.isDown("lshift", "rshift"),
    alt = love.keyboard.isDown("lalt", "ralt"),
  }
  -- While the game has the keyboard, keys are for the game (except
  -- shortcuts with Ctrl, the F keys, and Esc, which lets go).
  if (app.page == "play" or app.page == "code") and pages.play.focused and not ui.modal_open and not ui.menu_open() then
    if key == "escape" then
      ui.focus = nil
      return
    end
    if not ev.ctrl and not key:match("^f%d+$") then
      pages.play.keypressed(key)
      return
    end
  end
  -- Text boxes, menus and dialogs see every key first.
  ui.key(ev)
  if ui.focus and not global_while_typing(ev) then return end
  if (ui.modal_open or ui.menu_open()) and not ev.ctrl and not ev.key:match("^f%d+$") then return end
  commands.handle_key(ev)
end

function app.keyreleased(key) pages.play.keyreleased(key) end
function app.textinput(text) ui.textinput(text) end
function app.mousepressed(x, y, button, presses) ui.mousepressed(x, y, button, presses) end
function app.mousereleased(x, y, button) ui.mousereleased(x, y, button) end
function app.mousemoved(x, y) ui.mousemoved(x, y) end
function app.wheelmoved(x, y) ui.wheelmoved(x, y) end
-- A shared game dropped onto the window opens as a new project.
function app.filedropped(file)
  app.settle(function() pages.share.import_file(app, file) end)
end
function app.resize() window.remember() end
function app.focus() end

function app.quit()
  if app.project then
    pages.code.save_all(app)
    pages.art.save_all(app)
    pages.map.save_all(app)
    pages.sound.save_all(app)
  end
  window.remember()
  settings.save()
  if app.project and app.project:is_dirty() then
    app.pending = { after = function() love.event.quit() end }
    return true -- not yet: ask first
  end
  return false
end

return app
