-- The Share page: get your game in front of people.
--
--   a play file (.love) for anyone with LÖVE, a Windows game (on Windows),
--   a cartridge (.lunooka) others can open and remix, a GIF of the last
--   few seconds of play, a screenshot, and how to put it on itch.io.
--
-- Everything is saved in an "exports" folder that opens with one click.
local ui = require("ui")
local rect = require("ui.rect")
local export = require("core.export")
local gif = require("util.gif")

local theme = ui.theme
local lg = love.graphics

local share = { id = "share", title = "Share", icon = "share" }

local S = { job = nil, last = nil, guide = false }

local function show_folder(app)
  local dir = export.folder(app.project)
  love.filesystem.createDirectory(dir)
  love.system.openURL("file://" .. love.filesystem.getSaveDirectory() .. "/" .. dir)
end
share.show_folder = show_folder

local function saved(app, path, what)
  if path then
    S.last = path
    app.toast(what .. " saved. Click \"Show the folder\" to find it.", "success")
  end
end

function share.make_love(app)
  local p = app.project
  require("app.pages.code").save_all(app)
  local path, err = export.save(p, export.file_name(p, "love"), export.love_file(p))
  if not path then app.toast("Couldn't save it: " .. tostring(err), "danger") return end
  saved(app, path, "The play file")
end

function share.make_cartridge(app)
  local p = app.project
  require("app.pages.code").save_all(app)
  local path, err = export.save(p, export.file_name(p, "lunooka"), export.cartridge(p))
  if not path then app.toast("Couldn't save it: " .. tostring(err), "danger") return end
  saved(app, path, "The cartridge")
end

function share.make_windows(app)
  local p = app.project
  require("app.pages.code").save_all(app)
  local bytes, err = export.windows(p, export.love_file(p))
  if not bytes then app.toast("Couldn't make it: " .. tostring(err), "danger") return end
  local path, werr = export.save(p, export.file_name(p, "zip"):gsub("%.zip$", "-windows.zip"), bytes)
  if not path then app.toast("Couldn't save it: " .. tostring(werr), "danger") return end
  saved(app, path, "The Windows game")
end

function share.make_gif(app, scale)
  local frames = require("app.pages.play").clip()
  if #frames < 4 then
    app.toast("Play the game for a few seconds first, then make the GIF", "warning")
    return
  end
  S.job = { kind = "gif", job = gif.new(frames, { delay = 5, scale = scale or 2 }), app = app }
end

function share.screenshot(app)
  local img = require("app.pages.play").snapshot()
  if not img then app.toast("Play the game first, then take a picture", "warning") return end
  local p = app.project
  local name = export.file_name(p, "png"):gsub("%.png$", "") .. "-" .. os.date("%Y%m%d-%H%M%S") .. ".png"
  -- Bigger, with crisp pixels, so it looks good when shared.
  local w, h = img:getDimensions()
  local k = math.max(1, math.floor(960 / w))
  local big = love.image.newImageData(w * k, h * k)
  big:mapPixel(function(x, y) return img:getPixel(math.floor(x / k), math.floor(y / k)) end)
  local path, err = export.save(p, name, big:encode("png"):getString())
  if not path then app.toast("Couldn't save it: " .. tostring(err), "danger") return end
  saved(app, path, "The picture")
end

function share.update(dt, app)
  local j = S.job
  if not j then return end
  local ok, done, progress = pcall(j.job.step, j.job, 0.012)
  if not ok then
    S.job = nil
    app.toast("The GIF didn't work out: " .. tostring(done), "danger")
    return
  end
  j.progress = progress
  if done then
    S.job = nil
    local p = app.project
    local name = export.file_name(p, "gif"):gsub("%.gif$", "") .. "-" .. os.date("%Y%m%d-%H%M%S") .. ".gif"
    local path, err = export.save(p, name, j.job.result)
    if not path then app.toast("Couldn't save it: " .. tostring(err), "danger") return end
    saved(app, path, "The GIF")
  end
end

-- Opens a dropped .lunooka (or .love or .zip) file as a new project.
function share.import_file(app, file)
  local name = file:getFilename():match("([^/\\]+)$") or "shared"
  if not (name:match("%.lunooka$") or name:match("%.zip$") or name:match("%.love$")) then
    app.toast("Drop a .lunooka file here to open a shared game", "warning")
    return
  end
  local ok = file:open("r")
  if not ok then app.toast("Couldn't open " .. name, "danger") return end
  local bytes = file:read()
  file:close()
  local slug, err = export.import(bytes, name)
  if not slug then app.toast("Couldn't open it: " .. tostring(err), "danger") return end
  require("app.pages.home").refresh()
  app.open_project(slug)
  app.toast("Opened " .. (app.project and app.project.data.name or name) .. ". It's yours to change!", "success")
end

-- ----------------------------------------------------------------- page ---

local function size_text(n)
  if n >= 1024 * 1024 then return string.format("%.1f MB", n / 1048576) end
  return math.max(1, math.floor(n / 1024)) .. " KB"
end

-- A card with an icon, a title, a few words and its buttons.
local function card(r, icon, color, title, text, body)
  local c, m = theme.colors, theme.m
  ui.draw_rect(r, c.surface, m.radius + 2)
  local inner = rect.inset(r, 16)
  local top = rect.cut_top(inner, 34 * theme.zoom)
  ui.draw_rect(rect.new(top.x, top.y, top.h, top.h), theme.alpha(color, 0.18), m.radius)
  ui.icon(icon, top.x + top.h / 2, top.y + top.h / 2, 18, color)
  ui.draw_text(title, rect.new(top.x + top.h + 12, top.y, top.w, top.h), theme.fonts.heading, c.text, "left")
  rect.cut_top(inner, 8)
  ui.begin_layout(inner, { gap = 8 })
  ui.paragraph(text, { color = c.text_muted, font = theme.fonts.body })
  local l = ui.current_layout()
  local rest = rect.new(l.r.x, l.y, l.r.w, inner.y + inner.h - l.y)
  ui.end_layout()
  body(rest)
end

function share.draw(r, app)
  local c, m = theme.colors, theme.m
  local p = app.project
  local col = theme.page_color("share")
  ui.begin_scroll("share:page", rect.inset(r, m.pad), { gap = 14, pad = 8 })
  local l = ui.current_layout()
  local width = l.r.w
  ui.label("Share " .. p.data.name, { font = theme.fonts.title })
  ui.paragraph("Make files to send, post or put online. They're all kept in one folder.", { color = c.text_muted })
  local row = ui.row({ "190", "1" })
  if ui.button("Show the folder", { rect = row[1], icon = "folder", id = "sh:folder" }) then show_folder(app) end

  local cols = width > 900 * theme.zoom and 3 or (width > 560 * theme.zoom and 2 or 1)
  local ch = math.floor(214 * theme.zoom)
  local cards = {
    function(cr)
      card(cr, "play", c.coral, "Play file", "One file with your whole game in it. Anyone with LÖVE (love2d.org) can open it and play.",
        function(b)
          if ui.button("Make the play file", { rect = rect.new(b.x, b.y + b.h - m.row, b.w, m.row), variant = "primary",
            color = c.coral, id = "sh:love" }) then share.make_love(app) end
        end)
    end,
    function(cr)
      local can = export.can_make_windows()
      card(cr, "external", c.sky, "Windows game",
        can and "A folder with a program to double-click, for people without LÖVE. Zip and all." or
        "A program anyone on Windows can double-click. Open LuNooka on a Windows computer to make it.",
        function(b)
          if ui.button("Make the Windows game", { rect = rect.new(b.x, b.y + b.h - m.row, b.w, m.row), variant = "primary",
            color = c.sky, id = "sh:win", disabled = not can,
            tooltip = can and nil or "Only on Windows: LuNooka lends the game its own player" }) then share.make_windows(app) end
        end)
    end,
    function(cr)
      card(cr, "copy", c.lavender, "Cartridge",
        "Your whole project in one file. Others drop it onto LuNooka to open it, play it and remix it.",
        function(b)
          if ui.button("Make a cartridge", { rect = rect.new(b.x, b.y + b.h - m.row, b.w, m.row), variant = "primary",
            color = c.lavender, id = "sh:cart" }) then share.make_cartridge(app) end
        end)
    end,
    function(cr)
      local n = #require("app.pages.play").clip()
      local secs = math.floor(n / 20)
      card(cr, "sparkle", c.pink, "GIF",
        "The last few seconds of play, as a GIF that loops. Great for showing friends. " ..
        (n > 0 and ("Ready: " .. secs .. (secs == 1 and " second." or " seconds.")) or "Play the game first."),
        function(b)
          local br = rect.new(b.x, b.y + b.h - m.row, b.w, m.row)
          if S.job then
            ui.draw_rect(br, c.surface_active, m.radius)
            ui.draw_rect(rect.new(br.x, br.y, br.w * (S.job.progress or 0), br.h), theme.alpha(c.pink, 0.6), m.radius)
            ui.draw_text("Making it… " .. math.floor((S.job.progress or 0) * 100) .. "%", br, theme.fonts.label, c.text, "center")
          else
            local two = rect.columns(br, { 1, "110" }, 6)
            if ui.button("Make a GIF", { rect = two[1], variant = "primary", color = c.pink, id = "sh:gif", disabled = n < 4,
              tooltip = "Twice the game's size" }) then share.make_gif(app, 2) end
            if ui.button("Picture", { rect = two[2], id = "sh:png", icon = "art",
              tooltip = "A screenshot of the game right now" }) then share.screenshot(app) end
          end
        end)
    end,
    function(cr)
      card(cr, "heart", c.sunflower, "Put it on itch.io",
        "itch.io is a friendly place for games. Make a play file or a Windows game, then upload it there.",
        function(b)
          if ui.button(S.guide and "Hide the steps" or "Show me how", { rect = rect.new(b.x, b.y + b.h - m.row, b.w, m.row),
            id = "sh:itch" }) then S.guide = not S.guide end
        end)
    end,
    function(cr)
      card(cr, "folder", c.mint, "Open a shared game",
        "Got a .lunooka cartridge (or a play file made with LuNooka)? Drop it anywhere on this window to open it as a new game.",
        function() end)
    end,
  }
  local gap = 14
  local cw = math.floor((width - (cols - 1) * gap) / cols)
  for i = 1, #cards, cols do
    local rr = ui.next(ch)
    for k = 0, cols - 1 do
      local f = cards[i + k]
      if f then f(rect.new(rr.x + k * (cw + gap), rr.y, cw, ch)) end
    end
  end

  if S.guide then
    ui.label("Putting it on itch.io", { font = theme.fonts.heading })
    for i, step in ipairs({
      "Make an account at itch.io, then choose Upload new project.",
      "Give it the same name as your game, and pick \"Downloadable\" as the kind of project.",
      "Upload the Windows game zip (tick \"Windows\"), and the play file for everyone else.",
      "Add a GIF and a picture so people can see it: they make a big difference!",
      "Choose who can see it (try \"Restricted\" first, to test), and Save. You've shared a game!",
    }) do
      ui.paragraph(i .. ".  " .. step, { color = c.text, font = theme.fonts.body })
    end
  end

  -- What's in the folder.
  local list = export.list(p)
  if #list > 0 then
    ui.space(4)
    ui.label("In the folder", { font = theme.fonts.heading })
    for i, f in ipairs(list) do
      if i > 12 then break end
      local fr = ui.next(math.floor(28 * theme.zoom))
      if i % 2 == 0 then ui.draw_rect(fr, theme.alpha(c.text, 0.03), 4) end
      ui.draw_text(f.name, fr, theme.fonts.body, f.name == (S.last or ""):match("[^/]+$") and c.text or c.text_muted, "left", 8)
      ui.draw_text(size_text(f.size), fr, theme.fonts.small, c.text_faint, "right", 8)
    end
  end
  ui.end_scroll()
end

return share
