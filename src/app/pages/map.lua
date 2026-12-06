-- The Map page: paint levels with tiles from your sprites, and place the
-- things that start in them.
--
--   left:   the maps (a star marks the one the game starts on)
--   middle: tools, and the map
--   right:  tiles to paint with, and objects to place
--
-- Maps save themselves; the running game gets new tiles straight away.
local ui = require("ui")
local rect = require("ui.rect")
local project_mod = require("core.project")
local palette = require("engine.palette")
local world = require("engine.world")

local theme = ui.theme
local lg = love.graphics

local mapp = { id = "map", title = "Map", icon = "map" }

local SAVE_DELAY = 0.5

mapp.TOOLS = {
  { id = "paint", icon = "pencil", label = "Paint", key = "b", tip = "Paint tiles. Right-click rubs them out." },
  { id = "erase", icon = "eraser", label = "Rub out", key = "e", tip = "Rub tiles out." },
  { id = "fill", icon = "bucket", label = "Fill", key = "g", tip = "Fill an area with a tile." },
  { id = "box", icon = "rect_tool", label = "Box", key = "r", tip = "Drag to fill a box with a tile." },
  { id = "pick", icon = "picker", label = "Pick tile", key = "i", tip = "Click a tile on the map to paint with it." },
  { id = "place", icon = "plus", label = "Place", key = "p", tip = "Click to place the chosen object. Right-click removes one." },
  { id = "select", icon = "move", label = "Move things", key = "v", tip = "Drag placed things around. Delete removes one." },
}

local SIZES = {
  { "One screen", 20, 12 }, { "Wide", 60, 12 }, { "Tall", 20, 36 }, { "Big", 60, 36 },
}

local S

local function reset()
  S = {
    slug = nil, names = {}, current = nil, maps = {}, pending = {},
    tool = "paint", layer = 2, grid = true, screen = true,
    tileset = nil, tile = 1, object = nil, selected = nil,
    zoom = nil, pan_x = 0, pan_y = 0,
    sprites = nil, sprites_stamp = nil, stamp_timer = 0,
    drag = nil, dialog = nil, objects_info = {},
  }
end
reset()

local function refresh_names(app) S.names = app.project:map_names() end

function mapp.ensure(app)
  local p = app.project
  if not p then
    if S.slug then reset() end
    return false
  end
  if S.slug ~= p.slug then
    reset()
    S.slug = p.slug
    refresh_names(app)
    S.current = S.names[1]
  end
  return true
end

local function map_of(app, name)
  name = name or S.current
  if not name then return nil end
  if not S.maps[name] then
    local m = app.project:read_map(name)
    if not m then return nil end
    S.maps[name] = m
  end
  return S.maps[name]
end

function mapp.open(app, name)
  if not mapp.ensure(app) then return end
  S.current, S.zoom, S.pan_x, S.pan_y, S.selected = name, nil, 0, 0, nil
  app.go("map")
end

local function changed(name)
  S.pending[name] = 0
end

local function save_now(app, name)
  local m = S.maps[name]
  if not m then return end
  local ok, err = app.project:write_map(name, m)
  if ok then S.pending[name] = nil else app.toast("Couldn't save " .. name .. ": " .. tostring(err), "danger") end
  return ok
end

function mapp.save_all(app)
  local any = false
  for name in pairs(S.pending) do if save_now(app, name) then any = true end end
  if any then require("app.pages.play").map_saved(app) end
end

-- --------------------------------------------------------- art, for tiles ---

-- Pictures of every sprite, reloaded when the Art page changes them.
local function art_stamp(app)
  local parts = {}
  for _, n in ipairs(app.project:sprite_names()) do
    local info = love.filesystem.getInfo(app.project:art_path(n))
    local meta = love.filesystem.getInfo(app.project:art_path(n, "lua"))
    parts[#parts + 1] = n .. (info and info.modtime or 0) .. "/" .. (info and info.size or 0) .. "/" .. (meta and meta.size or 0)
  end
  return table.concat(parts, ";")
end

local function load_sprites(app)
  S.sprites = {}
  for name, s in pairs(app.project:sprites()) do
    local img = lg.newImage(s.strip)
    img:setFilter("nearest", "nearest")
    local quads = {}
    for i = 1, s.meta.frames or 1 do
      quads[i] = lg.newQuad((i - 1) * s.meta.w, 0, s.meta.w, s.meta.h, img:getDimensions())
    end
    S.sprites[name] = { image = img, quads = quads, meta = s.meta }
  end
  -- What each object looks like: its sprite (if the code names one) and colour.
  S.objects_info = {}
  for i, src in ipairs(app.project:sources()) do
    local sprite = src.text:match("\nsprite%s*=%s*[\"']([%w_]+)[\"']") or src.text:match("^sprite%s*=%s*[\"']([%w_]+)[\"']")
    local color = src.text:match("\ncolor%s*=%s*[\"']([#%w_]+)[\"']") or src.text:match("^color%s*=%s*[\"']([#%w_]+)[\"']")
    local w = tonumber(src.text:match("\nw%s*=%s*(%d+)"))
    local h = tonumber(src.text:match("\nh%s*=%s*(%d+)"))
    S.objects_info[src.name] = { sprite = sprite, color = color or world.DEFAULT_COLORS[(i - 1) % #world.DEFAULT_COLORS + 1],
      w = w, h = h }
  end
end

function mapp.update(dt, app)
  if not mapp.ensure(app) then return end
  local saved = false
  for name, t in pairs(S.pending) do
    t = t + dt
    S.pending[name] = t
    if t >= SAVE_DELAY and not S.drag then
      if save_now(app, name) then saved = true end
    end
  end
  if saved then require("app.pages.play").map_saved(app) end
  if app.page == "map" then
    S.stamp_timer = S.stamp_timer - dt
    if S.stamp_timer <= 0 or not S.sprites then
      S.stamp_timer = 1
      local st = art_stamp(app)
      if st ~= S.sprites_stamp or not S.sprites then
        S.sprites_stamp = st
        load_sprites(app)
      end
    end
  end
end

function mapp.undo(app)
  local m = map_of(app)
  if m and m:undo() then changed(S.current) S.selected = nil return true end
end

function mapp.redo(app)
  local m = map_of(app)
  if m and m:redo() then changed(S.current) S.selected = nil return true end
end

function mapp.set_tool(id) S.tool = id end
function mapp.toggle(what) S[what] = not S[what] end
function mapp.is_on(what) return S[what] end
function mapp.set_layer(i) S.layer = i end
function mapp.zoom_by(d)
  if S.zoom then S.zoom = math.max(0.5, math.min(8, S.zoom * (d > 0 and 1.25 or 0.8))) end
end

function mapp.delete_selected(app)
  local m = map_of(app)
  if m and S.selected and m.objects[S.selected] then
    m:remember("Remove")
    m:remove_object(S.selected)
    S.selected = nil
    changed(S.current)
  end
end

-- ------------------------------------------------------------- drawing ---

local function tile_value(m)
  if not S.tileset then return nil end
  return m:code(S.tileset, S.tile)
end

local function draw_tile(m, v, x, y, z, alpha)
  local sprite, frame = m:decode(v)
  local spr = sprite and S.sprites and S.sprites[sprite]
  if spr and spr.quads[frame] then
    lg.setColor(1, 1, 1, alpha or 1)
    lg.draw(spr.image, spr.quads[frame], x, y, 0, z, z)
  else
    lg.setColor(theme.alpha(theme.colors.danger, 0.4 * (alpha or 1)))
    lg.rectangle("fill", x, y, m.tile * z, m.tile * z)
  end
end

local function object_box(name)
  local info = S.objects_info[name] or {}
  local spr = info.sprite and S.sprites and S.sprites[info.sprite]
  local w, h = info.w, info.h
  if spr then
    local hb = spr.meta.hitbox or { w = spr.meta.w, h = spr.meta.h }
    w, h = w or hb.w, h or hb.h
  end
  return w or 16, h or 16, spr, info
end

local function draw_object(o, ox, oy, z, selected, ghost)
  local c = theme.colors
  local w, h, spr, info = object_box(o.name)
  local cx, cy = ox + o.x * z, oy + o.y * z
  if spr then
    local hb = spr.meta.hitbox or { x = 0, y = 0, w = spr.meta.w, h = spr.meta.h }
    lg.setColor(1, 1, 1, ghost and 0.6 or 1)
    lg.draw(spr.image, spr.quads[1], cx, cy, 0, z, z, hb.x + hb.w / 2, hb.y + hb.h / 2)
  else
    local col = palette.resolve(info.color) or palette.colors.coral
    lg.setColor(col[1], col[2], col[3], ghost and 0.5 or 0.9)
    lg.rectangle("fill", cx - w * z / 2, cy - h * z / 2, w * z, h * z, 2, 2)
  end
  if selected then
    lg.setColor(c.sunflower)
    lg.setLineWidth(2)
    lg.rectangle("line", cx - w * z / 2 - 3, cy - h * z / 2 - 3, w * z + 6, h * z + 6, 4, 4)
    lg.setLineWidth(1)
  end
  if z >= 1.5 then
    local f = theme.fonts.small
    local label = o.name
    local lw = f:getWidth(label) + 8
    local lr = rect.new(math.floor(cx - lw / 2), math.floor(cy - h * z / 2 - 18), lw, 16)
    ui.draw_rect(lr, theme.alpha(c.window, ghost and 0.5 or 0.75), 4)
    ui.draw_text(label, lr, f, c.text, "center")
  end
end

local function canvas(r, app, m)
  local c = theme.colors
  local t = m.tile
  if not S.zoom then
    -- Fill the height (wide maps scroll sideways), but not too big.
    local fit_all = math.min(r.w * 0.92 / (m.w * t), r.h * 0.92 / (m.h * t))
    local fit_h = r.h * 0.85 / (m.h * t)
    S.zoom = math.max(0.5, math.min(3, math.floor(math.max(fit_all, math.min(fit_h, 2)) * 4) / 4))
    S.pan_x, S.pan_y = 0, 0
  end
  local z = S.zoom
  local mw, mh = m.w * t * z, m.h * t * z
  local ox = math.floor(r.x + math.max(16, (r.w - mw) / 2) + S.pan_x)
  local oy = math.floor(r.y + math.max(16, (r.h - mh) / 2) + S.pan_y)
  local id = ui.id("map:canvas")
  local hovered, pressed, _, held = ui.interact(id, r)
  local mx, my = ui.input.mx, ui.input.my
  local wx, wy = (mx - ox) / z, (my - oy) / z
  local cx, cy = math.floor(wx / t), math.floor(wy / t)
  local right_pressed = ui.input.pressed[2] and hovered
  local right = love.mouse.isDown(2)

  -- Wheel zooms around the mouse; middle button or Space pans.
  if hovered and ui.input.wheel_y ~= 0 then
    local old = S.zoom
    mapp.zoom_by(ui.input.wheel_y)
    local k = S.zoom / old
    S.pan_x = S.pan_x + (mx - ox) * (1 - k)
    S.pan_y = S.pan_y + (my - oy) * (1 - k)
    ui.input.wheel_y = 0
  end
  local panning = love.mouse.isDown(3) or (love.keyboard.isDown("space") and (hovered or S.drag))
  if panning then
    if not S.pan_from then S.pan_from = { mx, my, S.pan_x, S.pan_y } end
    S.pan_x, S.pan_y = S.pan_from[3] + mx - S.pan_from[1], S.pan_from[4] + my - S.pan_from[2]
    ui.set_cursor("sizeall")
  else
    S.pan_from = nil
  end

  -- Tools.
  local tool = S.tool
  local name = S.current
  if not panning and (pressed or right_pressed) then
    local erase = right_pressed and not pressed
    if tool == "paint" or tool == "erase" then
      m:remember(tool == "erase" or erase and "Rub out" or "Paint")
      S.drag = { tool = "paint", value = (tool == "erase" or erase) and 0 or tile_value(m) }
      if not S.drag.value then
        app.toast("Pick a tile on the right first", "warning")
        S.drag = nil
      end
    elseif tool == "fill" and m:inside(cx, cy) then
      local v = erase and 0 or tile_value(m)
      if v then
        m:remember("Fill")
        if m:fill(S.layer, cx, cy, v) > 0 then changed(name) else table.remove(m.undos) end
      else
        app.toast("Pick a tile on the right first", "warning")
      end
    elseif tool == "box" then
      local v = erase and 0 or tile_value(m)
      if v then S.drag = { tool = "box", x = cx, y = cy, value = v } else app.toast("Pick a tile on the right first", "warning") end
    elseif tool == "pick" and m:inside(cx, cy) then
      local v = m:get(S.layer, cx, cy)
      if v == 0 then v = m:get(3 - S.layer, cx, cy) end
      local sprite, frame = m:decode(v)
      if sprite then S.tileset, S.tile, S.tool = sprite, frame, "paint" end
    elseif tool == "place" then
      if erase then
        local i = m:object_at(wx, wy, 10)
        if i then m:remember("Remove") m:remove_object(i) changed(name) end
      elseif S.object then
        if m:inside(cx, cy) then
          m:remember("Place")
          -- Things snap to the middle of a tile (hold Alt to place anywhere).
          local px, py = (cx + 0.5) * t, (cy + 0.5) * t
          if love.keyboard.isDown("lalt", "ralt") then px, py = math.floor(wx), math.floor(wy) end
          S.selected = m:add_object(S.object, px, py)
          changed(name)
        end
      else
        app.toast("Pick an object on the right first", "warning")
      end
    elseif tool == "select" then
      local i = m:object_at(wx, wy, 12)
      S.selected = i
      if i then
        m:remember("Move")
        local o = m.objects[i]
        S.drag = { tool = "move", dx = o.x - wx, dy = o.y - wy, moved = false }
      end
    end
  end
  local d = S.drag
  if d and (held or right) then
    if d.tool == "paint" and m:inside(cx, cy) then
      if m:set(S.layer, cx, cy, d.value) then changed(name) end
    elseif d.tool == "move" and S.selected and m.objects[S.selected] then
      local o = m.objects[S.selected]
      local nx, ny = wx + d.dx, wy + d.dy
      if not love.keyboard.isDown("lalt", "ralt") then
        nx, ny = (math.floor(nx / t) + 0.5) * t, (math.floor(ny / t) + 0.5) * t
      end
      if nx ~= o.x or ny ~= o.y then o.x, o.y = math.floor(nx), math.floor(ny) d.moved = true changed(name) end
    end
  elseif d and not held and not right then
    if d.tool == "box" then
      m:remember("Box")
      if m:rect(S.layer, math.max(0, d.x), math.max(0, d.y), math.min(m.w - 1, cx), math.min(m.h - 1, cy), d.value) > 0 then
        changed(name)
      else
        table.remove(m.undos)
      end
    elseif d.tool == "move" and not d.moved then
      table.remove(m.undos)
    elseif d.tool == "paint" and #m.undos > 0 and not S.pending[name] then
      table.remove(m.undos)
    end
    S.drag = nil
  end

  -- Paint the map.
  ui.push_clip(r)
  local bg = palette.colors.navy
  lg.setColor(bg)
  lg.rectangle("fill", ox, oy, mw, mh)
  local x1, y1 = math.max(0, math.floor((r.x - ox) / (t * z))), math.max(0, math.floor((r.y - oy) / (t * z)))
  local x2 = math.min(m.w - 1, math.floor((r.x + r.w - ox) / (t * z)))
  local y2 = math.min(m.h - 1, math.floor((r.y + r.h - oy) / (t * z)))
  for li = 1, #m.layers do
    local alpha = li == S.layer and 1 or 0.55
    local cells = m.layers[li].cells
    for yy = y1, y2 do
      for xx = x1, x2 do
        local v = cells[yy * m.w + xx]
        if v then draw_tile(m, v, ox + xx * t * z, oy + yy * t * z, z, alpha) end
      end
    end
  end
  if S.grid and t * z >= 8 then
    lg.setColor(1, 1, 1, 0.07)
    for xx = 0, m.w do lg.line(ox + xx * t * z + 0.5, oy, ox + xx * t * z + 0.5, oy + mh) end
    for yy = 0, m.h do lg.line(ox, oy + yy * t * z + 0.5, ox + mw, oy + yy * t * z + 0.5) end
  end
  -- Where the game's screen starts: what the player sees first.
  if S.screen then
    local gw, gh = app.project.data.game.width, app.project.data.game.height
    lg.setColor(theme.alpha(c.sunflower, 0.7))
    lg.setLineWidth(1.5)
    lg.rectangle("line", ox + 0.5, oy + 0.5, gw * z, gh * z)
    lg.setLineWidth(1)
  end
  -- Where players went while you played: warm colours where they spent time.
  if S.heat then
    local h = require("app.pages.play").heat_for(name)
    if h then
      local most = 1
      for _, v in pairs(h.cells) do if v > most then most = v end end
      for key, v in pairs(h.cells) do
        local hx, hy = key:match("^(-?%d+),(-?%d+)$")
        hx, hy = tonumber(hx), tonumber(hy)
        if hx then
          local k = math.min(1, (v / most) ^ 0.5)
          lg.setColor(1, 0.35 + 0.55 * (1 - k), 0.2, 0.15 + 0.55 * k)
          lg.rectangle("fill", ox + hx * h.cell * z, oy + hy * h.cell * z, h.cell * z, h.cell * z)
        end
      end
    end
  end
  for i, o in ipairs(m.objects) do draw_object(o, ox, oy, z, S.selected == i) end
  -- Previews under the mouse.
  if hovered and not panning then
    if (tool == "paint" or tool == "box" or tool == "fill") and m:inside(cx, cy) and S.tileset then
      local v = tile_value(m)
      if d and d.tool == "box" then
        local bx1, bx2 = math.min(d.x, cx), math.max(d.x, cx)
        local by1, by2 = math.min(d.y, cy), math.max(d.y, cy)
        for yy = math.max(0, by1), math.min(m.h - 1, by2) do
          for xx = math.max(0, bx1), math.min(m.w - 1, bx2) do draw_tile(m, v, ox + xx * t * z, oy + yy * t * z, z, 0.6) end
        end
      else
        draw_tile(m, v, ox + cx * t * z, oy + cy * t * z, z, 0.6)
      end
    end
    if tool == "place" and S.object and m:inside(cx, cy) then
      local px, py = (cx + 0.5) * t, (cy + 0.5) * t
      draw_object({ name = S.object, x = px, y = py }, ox, oy, z, false, true)
    end
    if m:inside(cx, cy) and tool ~= "select" and tool ~= "place" then
      lg.setColor(theme.alpha(c.text, 0.8))
      lg.rectangle("line", ox + cx * t * z + 0.5, oy + cy * t * z + 0.5, t * z - 1, t * z - 1)
    end
    ui.set_cursor(tool == "select" and "hand" or "crosshair")
  end
  ui.pop_clip()

  local info = m.w .. " × " .. m.h .. " tiles   ·   " .. math.floor(z * 100) .. "%"
  if hovered and m:inside(cx, cy) then info = "tile " .. cx .. ", " .. cy .. "   ·   " .. info end
  ui.draw_text(info, rect.new(r.x, r.y + r.h - 22, r.w - 10, 20), theme.fonts.small, c.text_faint, "right")
end

-- ------------------------------------------------------------- sidebar ---

local function map_menu(app, name)
  return {
    { label = "Start the game here", checked = app.project:start_map() == name, run = function()
      app.project.data.start_map = name
      app.project:save()
      require("app.pages.play").map_saved(app)
    end },
    { label = "Rename…", run = function() S.dialog = { kind = "rename", old = name, name = name, fresh = true } end },
    { separator = true },
    { label = "Delete…", run = function() S.dialog = { kind = "delete", name = name } end },
  }
end

local function sidebar(r, app)
  local c, m = theme.colors, theme.m
  ui.begin_layout(r, { gap = 2 })
  local head = ui.next(m.row)
  ui.draw_text("Maps", head, theme.fonts.label, c.text_muted, "left", 4)
  if ui.icon_button("plus", { rect = rect.new(head.x + head.w - m.row, head.y, m.row, m.row), id = "map:new",
    tooltip = "New map" }) then mapp.new_map() end
  local start = app.project:start_map()
  for _, name in ipairs(S.names) do
    local row = ui.next(math.floor(30 * theme.zoom))
    local id = ui.id("mapl:" .. name)
    local hovered, _, clicked = ui.interact(id, row)
    local sel = S.current == name
    if sel then ui.draw_rect(row, theme.alpha(theme.page_color("map"), 0.2), m.radius - 2)
    elseif hovered then ui.draw_rect(row, c.surface_hover, m.radius - 2) end
    if name == start then ui.icon("star", row.x + 14, row.y + row.h / 2, 13, c.sunflower)
    else ui.icon("map", row.x + 14, row.y + row.h / 2, 13, c.text_faint) end
    ui.draw_text(name, rect.new(row.x + 28, row.y, row.w - 36, row.h), sel and theme.fonts.label or theme.fonts.body,
      sel and c.text or c.text_muted, "left")
    if hovered then
      ui.set_cursor("hand")
      ui.tooltip(name == start and "The game starts here. Right-click for more." or "Right-click to start here, rename or delete")
    end
    if clicked then mapp.open(app, name) end
    if ui.right_clicked(row, id) then ui.context_menu(map_menu(app, name)) end
  end
  if #S.names > 0 then
    ui.space(8)
    ui.paragraph("The star is where the game starts. Things placed on a map appear when it starts. go_to(\"Name\") moves between maps.",
      { color = c.text_faint, font = theme.fonts.small })
  end
  ui.end_layout()
end

-- ------------------------------------------------------------- toolbar ---

local function toolbar(r, app, m)
  local c, mm = theme.colors, theme.m
  local x = rect.copy(r)
  for _, t in ipairs(mapp.TOOLS) do
    local b = rect.cut_left(x, mm.row)
    rect.cut_left(x, 2)
    if ui.button("", { rect = b, icon = t.icon, id = "mtool:" .. t.id, variant = S.tool == t.id and "primary" or "ghost",
      color = theme.page_color("map"), tooltip = t.label .. " (" .. t.key:upper() .. "). " .. t.tip }) then
      S.tool = t.id
    end
  end
  rect.cut_left(x, 10)
  local lr = rect.cut_left(x, 136 * theme.zoom)
  local sel, ch = ui.tabs("map:layer", { "Behind", "Ground" }, S.layer, { rect = lr, color = theme.page_color("map") })
  if ch then S.layer = sel end
  ui.interact(ui.id("map:layer-tip"), rect.new(lr.x, lr.y, 1, 1))
  rect.cut_left(x, 8)
  for _, tg in ipairs({ { "grid", "grid", "Show the tile grid" }, { "screen", "eye", "Show the size of the game's screen" },
    { "heat", "sparkle", "Playtest heat: where players went while you played" } }) do
    local b = rect.cut_left(x, mm.row)
    rect.cut_left(x, 2)
    if ui.button("", { rect = b, icon = tg[2], id = "mtog:" .. tg[1], variant = S[tg[1]] and "primary" or "ghost",
      color = c.sky, tooltip = tg[3] }) then S[tg[1]] = not S[tg[1]] end
  end
  local size = rect.cut_right(x, 74 * theme.zoom)
  if ui.button("Size…", { rect = size, id = "map:size", variant = "ghost", tooltip = "Change how many tiles big the map is" }) then
    S.dialog = { kind = "size", w = tostring(m.w), h = tostring(m.h) }
  end
  rect.cut_right(x, 2)
  if ui.icon_button("search", { rect = rect.cut_right(x, mm.row), id = "map:fit", tooltip = "Fit to the space (the mouse wheel zooms)" }) then S.zoom = nil end

end

-- ----------------------------------------------------------- right panel ---

local KIND_COLORS = { solid = "sunflower", oneway = "sky", ladder = "peach", water = "teal" }

local function right_panel(r, app, m)
  local c, mm = theme.colors, theme.m
  ui.begin_layout(r, { gap = 6 })
  ui.label("Tiles", { font = theme.fonts.label, color = c.text_muted })
  local names = app.project:sprite_names()
  if #names == 0 then
    ui.paragraph("Tiles come from sprites. Draw one on the Art page, and mark frames as solid, one-way, ladder or water.",
      { color = c.text_faint, font = theme.fonts.small })
    if ui.button("Go to Art", { id = "map:goart", icon = "art" }) then app.go("art") end
  else
    local idx = 1
    for i, n in ipairs(names) do if n == S.tileset then idx = i end end
    if not S.tileset or not S.sprites or not S.sprites[S.tileset] then S.tileset = names[idx] end
    local ni, nch = ui.dropdown("map:tileset", idx, names, { label = "From", label_weight = 0.3 })
    if nch then S.tileset, S.tile = names[ni], 1 end
    local spr = S.sprites and S.sprites[S.tileset]
    if spr then
      local n = #spr.quads
      local cell = math.floor(44 * theme.zoom)
      local cols = math.max(1, math.floor((r.w + 6) / (cell + 6)))
      local rows = math.ceil(n / cols)
      local grid = ui.next(rows * (cell + 6))
      for i = 1, n do
        local gx = grid.x + ((i - 1) % cols) * (cell + 6)
        local gy = grid.y + math.floor((i - 1) / cols) * (cell + 6)
        local cr = rect.new(gx, gy, cell, cell)
        local hovered, _, clicked = ui.interact(ui.id("tile:" .. i), cr)
        ui.draw_rect(cr, palette.colors.navy, 4)
        local k = math.min(cell / spr.meta.w, cell / spr.meta.h)
        if k >= 1 then k = math.floor(k) end
        lg.setColor(1, 1, 1, 1)
        lg.draw(spr.image, spr.quads[i], cr.x + (cell - spr.meta.w * k) / 2, cr.y + (cell - spr.meta.h * k) / 2, 0, k, k)
        local kind = spr.meta.tiles and spr.meta.tiles[i]
        if kind then
          lg.setColor(c[KIND_COLORS[kind]] or c.text)
          lg.rectangle("fill", cr.x + 3, cr.y + cell - 6, cell - 6, 3, 1.5, 1.5)
        end
        if S.tile == i then ui.draw_rect(rect.inset(cr, -2), theme.page_color("map"), 6, "line", 2.5)
        elseif hovered then ui.draw_rect(rect.inset(cr, -1), theme.alpha(c.text, 0.5), 5, "line", 1.5) end
        if hovered then
          ui.set_cursor("hand")
          ui.tooltip("Frame " .. i .. (kind and (": " .. kind) or ": just for looks (mark it on the Art page)"))
        end
        if clicked then
          S.tile = i
          if S.tool ~= "fill" and S.tool ~= "box" then S.tool = "paint" end
        end
      end
      -- A key for the coloured lines.
      local key = ui.next(18)
      local kx = key.x
      for _, kind in ipairs({ "solid", "oneway", "ladder", "water" }) do
        lg.setColor(c[KIND_COLORS[kind]])
        lg.rectangle("fill", kx, key.y + 7, 10, 3, 1.5, 1.5)
        ui.draw_text(kind, rect.new(kx + 13, key.y, 60, 18), theme.fonts.small, c.text_faint, "left")
        kx = kx + theme.fonts.small:getWidth(kind) + 24
      end
    end
  end

  ui.space(8)
  ui.label("Things to place", { font = theme.fonts.label, color = c.text_muted })
  local rh = math.floor(28 * theme.zoom)
  for _, name in ipairs(app.project:object_names()) do
    if name ~= "Game" and name ~= "Tests" then
      local row = ui.next(rh)
      local hovered, _, clicked = ui.interact(ui.id("mobj:" .. name), row)
      local sel = S.object == name
      if sel then ui.draw_rect(row, theme.alpha(theme.page_color("map"), 0.22), mm.radius - 2)
      elseif hovered then ui.draw_rect(row, c.surface_hover, mm.radius - 2) end
      local info = S.objects_info[name] or {}
      local col = palette.resolve(info.color) or palette.colors.coral
      lg.setColor(col)
      lg.rectangle("fill", row.x + 8, row.y + row.h / 2 - 5, 10, 10, 3, 3)
      ui.draw_text(name, rect.new(row.x + 26, row.y, row.w - 30, row.h), theme.fonts.body, sel and c.text or c.text_muted, "left")
      local count = 0
      for _, o in ipairs(m.objects) do if o.name == name then count = count + 1 end end
      if count > 0 then ui.draw_text("×" .. count, rect.new(row.x, row.y, row.w - 8, row.h), theme.fonts.small, c.text_faint, "right") end
      if hovered then ui.set_cursor("hand") end
      if clicked then S.object, S.tool = name, "place" end
    end
  end

  -- Heat from playtests.
  if S.heat then
    ui.space(8)
    local h = require("app.pages.play").heat_for(S.current)
    local row = ui.row({ 1, "90" })
    ui.draw_text(h and "Warm: where players spent time" or "Play this map to see where players go",
      row[1], theme.fonts.small, c.text_muted, "left")
    if h and ui.button("Forget", { rect = row[2], variant = "ghost", id = "heat:clear",
      tooltip = "Start the heat again from nothing" }) then
      require("app.pages.play").clear_heat(app, S.current)
    end
  end

  -- The placed thing that's chosen.
  local o = S.selected and m.objects[S.selected]
  if o then
    ui.space(8)
    local row = ui.row({ 1, "90" })
    ui.draw_text(o.name .. " at " .. math.floor(o.x) .. ", " .. math.floor(o.y), row[1], theme.fonts.body, c.text, "left")
    if ui.button("Remove", { rect = row[2], variant = "ghost", icon = "trash", id = "mobj:remove" }) then mapp.delete_selected(app) end
  end
  ui.end_layout()
end

-- ------------------------------------------------------------- dialogs ---

local function name_problem(app, n, except)
  if n == "" then return "Give it a name" end
  if not project_mod.valid_name(n) then return "Use letters, numbers and _ only, starting with a letter" end
  if n ~= except and app.project:has_map(n) then return "There's already one called " .. n end
end

local function dialogs(app)
  local d = S.dialog
  if not d then return end
  local c = theme.colors
  local function done() S.dialog = nil end
  if d.kind == "new" then
    local open = ui.modal("map:new", true, { title = "New map", width = 480, height = 262 }, function(r, close)
      ui.begin_layout(r)
      if d.fresh then ui.set_focus(ui.id("name")) d.fresh = false end
      local n, _, sub = ui.text_input("name", d.name, { placeholder = "A name, like Level1 or Cave", max_len = 40 })
      d.name = n:gsub("%s", "_")
      local problem = name_problem(app, d.name)
      ui.label(problem and d.name ~= "" and problem or "Go there in code with go_to(\"" .. (d.name ~= "" and d.name or "…") .. "\")",
        { font = theme.fonts.small, color = problem and d.name ~= "" and c.danger or c.text_faint })
      local row = ui.row({ 1, 1, 1, 1 })
      for i, sz in ipairs(SIZES) do
        if ui.button(sz[1], { rect = row[i], id = "msz:" .. i, variant = d.size == i and "primary" or "default",
          color = theme.page_color("map"), tooltip = sz[2] .. " × " .. sz[3] .. " tiles" }) then d.size = i end
      end
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "mnew:cancel" }) then close() done() end
      local ok = not problem
      if ui.button("Make it", { rect = cols[3], variant = "primary", color = theme.page_color("map"), id = "mnew:ok",
        disabled = not ok }) or (ok and sub) then
        close()
        done()
        local sz = SIZES[d.size]
        local made, err = app.project:add_map(d.name, sz[2], sz[3])
        if made then
          refresh_names(app)
          mapp.open(app, d.name)
          require("app.pages.play").map_saved(app)
          app.toast("Made " .. d.name .. ". Pick a tile on the right and paint!", "success")
        else
          app.toast("Couldn't make it: " .. tostring(err), "danger")
        end
      end
      ui.end_layout()
    end)
    if not open then done() end
  elseif d.kind == "rename" then
    local open = ui.modal("map:rename", true, { title = "Rename " .. d.old, width = 440, height = 220 }, function(r, close)
      ui.begin_layout(r)
      if d.fresh then ui.set_focus(ui.id("name")) d.fresh = false end
      local n, _, sub = ui.text_input("name", d.name, { max_len = 40 })
      d.name = n:gsub("%s", "_")
      local problem = name_problem(app, d.name, d.old)
      ui.label(problem or "Code that says go_to(\"" .. d.old .. "\") will need the new name.",
        { font = theme.fonts.small, color = problem and c.danger or c.text_faint })
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "mren:cancel" }) then close() done() end
      local ok = not problem and d.name ~= d.old
      if ui.button("Rename", { rect = cols[3], variant = "primary", color = theme.page_color("map"), id = "mren:ok",
        disabled = not ok }) or (ok and sub) then
        close()
        done()
        save_now(app, d.old)
        if app.project:rename_map(d.old, d.name) then
          S.maps[d.name], S.maps[d.old] = S.maps[d.old], nil
          if S.current == d.old then S.current = d.name end
          refresh_names(app)
          require("app.pages.play").map_saved(app)
        end
      end
      ui.end_layout()
    end)
    if not open then done() end
  elseif d.kind == "delete" then
    local open = ui.modal("map:delete", true, { title = "Delete " .. d.name .. "?", width = 440, height = 200 }, function(r, close)
      ui.begin_layout(r)
      ui.paragraph("Its tiles and placed things go too.")
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "mdel:cancel" }) then close() done() end
      if ui.button("Delete", { rect = cols[3], variant = "danger", id = "mdel:ok" }) then
        close()
        done()
        S.pending[d.name], S.maps[d.name] = nil, nil
        app.project:delete_map(d.name)
        refresh_names(app)
        if S.current == d.name then S.current = S.names[1] S.zoom = nil end
        require("app.pages.play").map_saved(app)
      end
      ui.end_layout()
    end)
    if not open then done() end
  elseif d.kind == "size" then
    local m = map_of(app)
    local open = ui.modal("map:size", true, { title = "Map size", width = 400, height = 220 }, function(r, close)
      ui.begin_layout(r)
      local row = ui.row({ 1, "20", 1 })
      local wt, _, s1 = ui.text_input("w", d.w, { rect = row[1], max_len = 3 })
      ui.draw_text("×", row[2], theme.fonts.body, c.text_muted, "center")
      local ht, _, s2 = ui.text_input("h", d.h, { rect = row[3], max_len = 3 })
      d.w, d.h = wt:gsub("%D", ""), ht:gsub("%D", "")
      local w, h = tonumber(d.w), tonumber(d.h)
      local ok = m and w and h and w >= 1 and h >= 1 and w <= 400 and h <= 400
      ui.label(ok and "In tiles. Tiles outside the new size are cut off." or "From 1 to 400 tiles each way",
        { font = theme.fonts.small, color = ok and c.text_faint or c.danger })
      ui.space(6)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "msize:cancel" }) then close() done() end
      if ui.button("Change", { rect = cols[3], variant = "primary", color = theme.page_color("map"), id = "msize:ok",
        disabled = not ok }) or (ok and (s1 or s2)) then
        close()
        done()
        m:remember("Size")
        m:resize(w, h)
        S.zoom = nil
        changed(S.current)
      end
      ui.end_layout()
    end)
    if not open then done() end
  end
end

function mapp.new_map()
  S.dialog = { kind = "new", name = #S.names == 0 and "Level1" or "", size = 2, fresh = true }
end

-- ------------------------------------------------------------------ page ---

function mapp.draw(r, app)
  if not mapp.ensure(app) then return end
  local c, mm = theme.colors, theme.m
  local inner = rect.inset(r, mm.pad)
  local side = rect.cut_left(inner, math.floor(math.min(210 * theme.zoom, inner.w * 0.2)))
  rect.cut_left(inner, mm.gap)
  local right = rect.cut_right(inner, math.floor(math.min(250 * theme.zoom, inner.w * 0.26)))
  rect.cut_right(inner, mm.gap)
  ui.draw_rect(side, c.panel_header, mm.radius)
  ui.push_clip(side)
  sidebar(rect.inset(side, 8), app)
  ui.pop_clip()

  if S.current and not app.project:has_map(S.current) then S.current = S.names[1] end
  local m = map_of(app)
  if not m then
    ui.begin_layout(rect.center(inner, math.min(inner.w, 440 * theme.zoom), 230 * theme.zoom))
    local l = ui.current_layout()
    ui.icon("map", l.r.x + l.r.w / 2, l.y + 24, 40, theme.page_color("map"))
    ui.space(56)
    ui.label("Make your first map", { font = theme.fonts.title, align = "center" })
    ui.paragraph("Maps are the levels of your game: paint the ground with tiles, then place the things that start there.",
      { align = "center" })
    ui.space(8)
    local row = ui.row({ 1, "180", 1 })
    if ui.button("New map", { rect = row[2], icon = "plus", variant = "primary", color = theme.page_color("map"),
      id = "map:first" }) then mapp.new_map() end
    ui.end_layout()
    dialogs(app)
    return
  end
  if not S.sprites then load_sprites(app) end
  local bar = rect.cut_top(inner, mm.row)
  rect.cut_top(inner, mm.gap)
  toolbar(bar, app, m)
  ui.draw_rect(inner, theme.mix(c.window, c.panel, 0.4), mm.radius)
  canvas(inner, app, m)
  ui.draw_rect(right, c.panel_header, mm.radius)
  ui.push_clip(right)
  right_panel(rect.inset(right, 10), app, m)
  ui.pop_clip()
  dialogs(app)
end

return mapp
