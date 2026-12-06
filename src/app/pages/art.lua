-- The Art page: draw sprites pixel by pixel, with frames for animation.
--
--   left:   the sprites in the game
--   middle: tools, the canvas, and the frames along the bottom
--   right:  colours, a live preview, and what the game needs to know
--           (the hitbox, and what kind of tile each frame is)
--
-- Art saves itself a moment after you stop drawing.
local ui = require("ui")
local rect = require("ui.rect")
local Sprite = require("core.sprite")
local project_mod = require("core.project")
local palette = require("engine.palette")

local theme = ui.theme
local lg = love.graphics

local art = { id = "art", title = "Art", icon = "art" }

local SAVE_DELAY = 0.5
local CLEAR = { 0, 0, 0, 0 }

art.TOOLS = {
  { id = "pencil", icon = "pencil", label = "Pencil", key = "b", tip = "Draw pixels. Right-click draws with the second colour." },
  { id = "eraser", icon = "eraser", label = "Eraser", key = "e", tip = "Rub pixels out." },
  { id = "fill", icon = "bucket", label = "Fill", key = "g", tip = "Fill an area of one colour." },
  { id = "line", icon = "line_tool", label = "Line", key = "l", tip = "Drag to draw a straight line." },
  { id = "rect", icon = "rect_tool", label = "Box", key = "r", tip = "Drag to draw a box." },
  { id = "ellipse", icon = "ellipse_tool", label = "Circle", key = "o", tip = "Drag to draw a circle or oval." },
  { id = "picker", icon = "picker", label = "Pick colour", key = "i", tip = "Click a pixel to use its colour." },
  { id = "move", icon = "move", label = "Move", key = "m", tip = "Drag to slide the whole frame around." },
  { id = "hitbox", icon = "hitbox", label = "Hitbox", key = "h", tip = "Drag to set the hitbox: the part that touches things." },
}

local SIZES = { { 8, 8 }, { 16, 16 }, { 24, 24 }, { 32, 32 }, { 16, 32 }, { 64, 64 } }
local TILE_NAMES = { "Not a tile", "Solid", "One-way", "Ladder", "Water" }
local TILE_KINDS = { false, "solid", "oneway", "ladder", "water" }

local S

local function reset()
  S = {
    slug = nil, names = {}, current = nil,
    sprites = {},       -- name → Sprite (the ones opened)
    images = {},        -- name → { [frame] = { image, data } }
    thumbs = {},        -- name → Image of the first frame (for the list)
    pending = {},
    frame = 1, sel_from = nil,
    tool = "pencil", filled = false, mirror = false, grid = true, onion = false,
    primary = { palette.colors.coral[1], palette.colors.coral[2], palette.colors.coral[3], 1 },
    secondary = { 0, 0, 0, 0 },
    zoom = nil, pan_x = 0, pan_y = 0,
    playing = false, play_t = 0, anim = nil,
    drag = nil, dialog = nil,
  }
end
reset()

-- ---------------------------------------------------------------- loading ---

local function refresh_names(app)
  S.names = app.project:sprite_names()
end

function art.ensure(app)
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

local function sprite(app, name)
  name = name or S.current
  if not name then return nil end
  if not S.sprites[name] then
    local s = app.project:read_sprite(name)
    if not s then return nil end
    S.sprites[name] = s
  end
  return S.sprites[name]
end

function art.open(app, name)
  if not art.ensure(app) then return end
  S.current = name
  S.frame, S.sel_from, S.zoom, S.pan_x, S.pan_y, S.anim = 1, nil, nil, 0, 0, nil
  app.go("art")
end

-- A picture of a frame for the screen, kept up to date with its pixels.
local function frame_image(name, s, i)
  S.images[name] = S.images[name] or {}
  local e = S.images[name][i]
  local data = s.frames[i]
  if not data then return nil end
  if not e or e.data ~= data or e.version ~= s.version or e.w ~= s.w or e.h ~= s.h then
    if e and e.data == data and e.w == s.w and e.h == s.h then
      e.image:replacePixels(data)
    else
      e = { image = lg.newImage(data), data = data, w = s.w, h = s.h }
      e.image:setFilter("nearest", "nearest")
      S.images[name][i] = e
    end
    e.version = s.version
  end
  return e.image
end

local function changed(name)
  local s = S.sprites[name]
  if s then s:touch() end
  S.pending[name] = 0
  S.thumbs[name] = nil
end

local function save_now(app, name)
  local s = S.sprites[name]
  if not s then return end
  local ok, err = app.project:write_sprite(name, s)
  if ok then S.pending[name] = nil else app.toast("Couldn't save " .. name .. ": " .. tostring(err), "danger") end
  return ok
end

function art.save_all(app)
  local any = false
  for name in pairs(S.pending) do if save_now(app, name) then any = true end end
  if any then require("app.pages.play").art_saved(app) end
end

function art.update(dt, app)
  if not art.ensure(app) then return end
  local saved = false
  for name, t in pairs(S.pending) do
    t = t + dt
    S.pending[name] = t
    if t >= SAVE_DELAY and not S.drag then
      if save_now(app, name) then saved = true end
    end
  end
  if saved then require("app.pages.play").art_saved(app) end
  if S.playing then S.play_t = S.play_t + dt end
end

function art.undo(app)
  local s = sprite(app)
  if s and s:undo() then
    S.frame = math.min(S.frame, #s.frames)
    changed(S.current)
    return true
  end
end

function art.redo(app)
  local s = sprite(app)
  if s and s:redo() then
    S.frame = math.min(S.frame, #s.frames)
    changed(S.current)
    return true
  end
end

function art.set_tool(id) S.tool = id end
function art.swap_colors() S.primary, S.secondary = S.secondary, S.primary end
function art.toggle(what) S[what] = not S[what] end
function art.is_on(what) return S[what] end

function art.step_frame(app, d)
  local s = sprite(app)
  if not s then return end
  S.frame = (S.frame - 1 + d) % #s.frames + 1
  S.sel_from = nil
end

function art.toggle_play() S.playing = not S.playing S.play_t = 0 end

function art.zoom_by(d)
  if S.zoom then S.zoom = math.max(1, math.min(64, S.zoom + d * math.max(1, math.floor(S.zoom / 4)))) end
end

-- ------------------------------------------------------------ colours ---

local function to_hsv(c)
  local r, g, b = c[1], c[2], c[3]
  local mx, mn = math.max(r, g, b), math.min(r, g, b)
  local d = mx - mn
  local h = 0
  if d > 0 then
    if mx == r then h = ((g - b) / d) % 6
    elseif mx == g then h = (b - r) / d + 2
    else h = (r - g) / d + 4 end
    h = h * 60
  end
  return h, mx > 0 and d / mx or 0, mx
end

local function from_hsv(h, s, v)
  local c = v * s
  local x = c * (1 - math.abs((h / 60) % 2 - 1))
  local m = v - c
  local r, g, b
  if h < 60 then r, g, b = c, x, 0
  elseif h < 120 then r, g, b = x, c, 0
  elseif h < 180 then r, g, b = 0, c, x
  elseif h < 240 then r, g, b = 0, x, c
  elseif h < 300 then r, g, b = x, 0, c
  else r, g, b = c, 0, x end
  return { r + m, g + m, b + m, 1 }
end

local function hex_of(c)
  if (c[4] or 1) == 0 then return "clear" end
  return string.format("#%02X%02X%02X", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

local function same_color(a, b)
  if (a[4] or 1) == 0 and (b[4] or 1) == 0 then return true end
  return math.abs(a[1] - b[1]) < 0.003 and math.abs(a[2] - b[2]) < 0.003 and math.abs(a[3] - b[3]) < 0.003
    and math.abs((a[4] or 1) - (b[4] or 1)) < 0.003
end

local function checker(r, size)
  local c = theme.colors
  ui.draw_rect(r, theme.mix(c.surface, c.text, 0.12))
  lg.setColor(theme.mix(c.surface, c.text, 0.2))
  ui.push_clip(r)
  for y = 0, math.ceil(r.h / size) do
    for x = 0, math.ceil(r.w / size) do
      if (x + y) % 2 == 0 then lg.rectangle("fill", r.x + x * size, r.y + y * size, size, size) end
    end
  end
  ui.pop_clip()
end

local function swatch(r, col, selected, id, tip)
  local c = theme.colors
  local hovered, pressed = ui.interact(id, r)
  local right = ui.right_clicked(r, id)
  if (col[4] or 1) == 0 then
    checker(r, math.max(3, math.floor(r.w / 4)))
    lg.setColor(c.danger)
    lg.setLineWidth(1.5)
    lg.line(r.x + 3, r.y + r.h - 3, r.x + r.w - 3, r.y + 3)
    lg.setLineWidth(1)
  else
    ui.draw_rect(r, col, 4)
  end
  if selected then ui.draw_rect(rect.inset(r, -2), c.text, 6, "line", 2)
  elseif hovered then ui.draw_rect(rect.inset(r, -1), theme.alpha(c.text, 0.5), 5, "line", 1.5) end
  if hovered then ui.set_cursor("hand") if tip then ui.tooltip(tip) end end
  return pressed, right
end

-- ----------------------------------------------------------- the canvas ---

local function canvas_geometry(r, s)
  if not S.zoom then
    S.zoom = math.max(1, math.min(48, math.floor(math.min(r.w * 0.85 / s.w, r.h * 0.85 / s.h))))
    S.pan_x, S.pan_y = 0, 0
  end
  local z = S.zoom
  local cw, ch = s.w * z, s.h * z
  local x = math.floor(r.x + (r.w - cw) / 2 + S.pan_x)
  local y = math.floor(r.y + (r.h - ch) / 2 + S.pan_y)
  return rect.new(x, y, cw, ch), z
end

local function pixel_at(cr, z, mx, my)
  return math.floor((mx - cr.x) / z), math.floor((my - cr.y) / z)
end

local function draw_shape(s, f, tool, x1, y1, x2, y2, col)
  if tool == "line" then s:line(f, x1, y1, x2, y2, col, S.mirror)
  elseif tool == "rect" then s:rect(f, x1, y1, x2, y2, col, S.filled, S.mirror)
  elseif tool == "ellipse" then s:ellipse(f, x1, y1, x2, y2, col, S.filled, S.mirror) end
end

local function canvas(r, app, s)
  local c = theme.colors
  local name = S.current
  local cr, z = canvas_geometry(r, s)
  local id = ui.id("art:canvas")
  local area_hovered = ui.interact(ui.id("art:canvas-area"), r)
  local hovered, pressed, _, held = ui.interact(id, rect.inset(cr, -math.max(z * 2, 24)))
  local mx, my = ui.input.mx, ui.input.my
  local px, py = pixel_at(cr, z, mx, my)
  local right = love.mouse.isDown(2)
  local right_pressed = ui.input.pressed[2] and ui.mouse_in(rect.inset(cr, -math.max(z * 2, 24)))

  -- Wheel zooms; dragging with the middle button (or Space held) pans.
  if (hovered or area_hovered) and ui.input.wheel_y ~= 0 then
    local old = S.zoom
    art.zoom_by(ui.input.wheel_y > 0 and 1 or -1)
    -- Keep the pixel under the mouse where it is.
    local k = S.zoom / old
    local cx, cy = r.x + r.w / 2 + S.pan_x, r.y + r.h / 2 + S.pan_y
    S.pan_x = S.pan_x + (mx - cx) * (1 - k)
    S.pan_y = S.pan_y + (my - cy) * (1 - k)
    ui.input.wheel_y = 0
    cr, z = canvas_geometry(r, s)
    px, py = pixel_at(cr, z, mx, my)
  end
  local panning = love.mouse.isDown(3) or (love.keyboard.isDown("space") and (hovered or area_hovered or S.drag))
  if panning then
    if not S.pan_from then S.pan_from = { mx, my, S.pan_x, S.pan_y } end
    S.pan_x = S.pan_from[3] + mx - S.pan_from[1]
    S.pan_y = S.pan_from[4] + my - S.pan_from[2]
    ui.set_cursor("sizeall")
  else
    S.pan_from = nil
  end

  -- Drawing.
  local f = S.frame
  local tool = S.tool
  if not panning and (pressed or right_pressed) and s.frames[f] then
    local col = (right_pressed and not pressed) and S.secondary or S.primary
    if tool == "eraser" then col = CLEAR end
    if love.keyboard.isDown("lalt", "ralt") and tool ~= "picker" then tool = "picker" end
    S.playing = false
    if tool == "picker" then
      if s:inside(px, py) then
        local pr, pg, pb, pa = s:get(f, px, py)
        if right_pressed and not pressed then S.secondary = { pr, pg, pb, pa } else S.primary = { pr, pg, pb, pa } end
      end
    elseif tool == "fill" then
      s:remember("Fill")
      if s:fill(f, px, py, col) > 0 then changed(name) else table.remove(s.undos) end
    else
      s:remember(({ pencil = "Draw", eraser = "Rub out", line = "Line", rect = "Box", ellipse = "Circle",
        move = "Move", hitbox = "Hitbox" })[tool] or "Draw")
      S.drag = { tool = tool, x = px, y = py, lx = px, ly = py, col = col, base = s.frames[f]:clone() }
      if tool == "pencil" or tool == "eraser" then
        s:set(f, px, py, col, S.mirror)
        changed(name)
      end
    end
  end
  local d = S.drag
  if d and (held or (right and not ui.input.down[1])) then
    if d.tool == "pencil" or d.tool == "eraser" then
      if px ~= d.lx or py ~= d.ly then
        s:line(f, d.lx, d.ly, px, py, d.col, S.mirror)
        d.lx, d.ly = px, py
        changed(name)
      end
    elseif d.tool == "line" or d.tool == "rect" or d.tool == "ellipse" then
      s.frames[f]:paste(d.base, 0, 0, 0, 0, s.w, s.h)
      local x2, y2 = px, py
      if love.keyboard.isDown("lshift", "rshift") and d.tool ~= "line" then
        -- Shift keeps it square (or round).
        local n = math.max(math.abs(x2 - d.x), math.abs(y2 - d.y))
        x2 = d.x + (x2 >= d.x and n or -n)
        y2 = d.y + (y2 >= d.y and n or -n)
      end
      draw_shape(s, f, d.tool, d.x, d.y, x2, y2, d.col)
      changed(name)
    elseif d.tool == "move" then
      s.frames[f]:paste(d.base, 0, 0, 0, 0, s.w, s.h)
      s:shift(f, px - d.x, py - d.y)
      changed(name)
    elseif d.tool == "hitbox" then
      local x1, x2 = math.min(d.x, px), math.max(d.x, px)
      local y1, y2 = math.min(d.y, py), math.max(d.y, py)
      x1, y1 = math.max(0, x1), math.max(0, y1)
      x2, y2 = math.min(s.w - 1, x2), math.min(s.h - 1, y2)
      s.hitbox = { x = x1, y = y1, w = math.max(1, x2 - x1 + 1), h = math.max(1, y2 - y1 + 1) }
      changed(name)
    end
  elseif d and not held and not right then
    S.drag = nil
  end

  -- Paint: the frame on a checkerboard, the frame before (onion skin), a grid.
  ui.push_clip(r)
  ui.draw_shadow(cr, 2)
  checker(cr, math.max(4, z * (s.w >= 32 and 2 or 1)))
  if S.onion and #s.frames > 1 then
    local prev = (f - 2) % #s.frames + 1
    local img = frame_image(name, s, prev)
    lg.setColor(1, 1, 1, 0.3)
    lg.draw(img, cr.x, cr.y, 0, z, z)
  end
  local img = frame_image(name, s, f)
  if img then
    lg.setColor(1, 1, 1, 1)
    lg.draw(img, cr.x, cr.y, 0, z, z)
  end
  if S.grid and z >= 6 then
    lg.setColor(theme.alpha(c.text, 0.09))
    for x = 1, s.w - 1 do lg.line(cr.x + x * z + 0.5, cr.y, cr.x + x * z + 0.5, cr.y + cr.h) end
    for y = 1, s.h - 1 do lg.line(cr.x, cr.y + y * z + 0.5, cr.x + cr.w, cr.y + y * z + 0.5) end
    if s.w >= 16 then
      lg.setColor(theme.alpha(c.text, 0.18))
      for x = 8, s.w - 1, 8 do lg.line(cr.x + x * z + 0.5, cr.y, cr.x + x * z + 0.5, cr.y + cr.h) end
      for y = 8, s.h - 1, 8 do lg.line(cr.x, cr.y + y * z + 0.5, cr.x + cr.w, cr.y + y * z + 0.5) end
    end
  end
  if S.mirror then
    lg.setColor(theme.alpha(c.sky, 0.7))
    lg.setLineWidth(1.5)
    lg.line(cr.x + cr.w / 2, cr.y - 6, cr.x + cr.w / 2, cr.y + cr.h + 6)
    lg.setLineWidth(1)
  end
  -- The hitbox, dashed, when it matters.
  if S.tool == "hitbox" or S.show_hitbox then
    local hb = s.hitbox
    local hx, hy, hw, hh = cr.x + hb.x * z, cr.y + hb.y * z, hb.w * z, hb.h * z
    lg.setColor(theme.alpha(c.mint, 0.12))
    lg.rectangle("fill", hx, hy, hw, hh)
    lg.setColor(c.mint)
    lg.setLineWidth(2)
    local dash = 6
    for x = hx, hx + hw - 1, dash * 2 do
      lg.line(x, hy, math.min(x + dash, hx + hw), hy)
      lg.line(x, hy + hh, math.min(x + dash, hx + hw), hy + hh)
    end
    for y = hy, hy + hh - 1, dash * 2 do
      lg.line(hx, y, hx, math.min(y + dash, hy + hh))
      lg.line(hx + hw, y, hx + hw, math.min(y + dash, hy + hh))
    end
    lg.setLineWidth(1)
  end
  -- Where the next pixel goes.
  if hovered and s:inside(px, py) and not panning then
    local show = S.tool ~= "picker" and S.tool ~= "move" and S.tool ~= "hitbox"
    if show then
      local col = S.tool == "eraser" and { 1, 1, 1, 0.35 } or { S.primary[1], S.primary[2], S.primary[3], 0.6 }
      lg.setColor(col)
      lg.rectangle("fill", cr.x + px * z, cr.y + py * z, z, z)
      if S.mirror then lg.rectangle("fill", cr.x + (s.w - 1 - px) * z, cr.y + py * z, z, z) end
    end
    lg.setColor(theme.alpha(c.text, 0.85))
    lg.rectangle("line", cr.x + px * z + 0.5, cr.y + py * z + 0.5, z - 1, z - 1)
    ui.set_cursor(S.tool == "move" and "sizeall" or "crosshair")
  end
  ui.pop_clip()

  -- Where the mouse is, and how big things are.
  local info = s.w .. " × " .. s.h .. "   ·   " .. math.floor(z * 100) .. "%"
  if hovered and s:inside(px, py) then info = "x " .. px .. ", y " .. py .. "   ·   " .. info end
  ui.draw_text(info, rect.new(r.x, r.y + r.h - 22, r.w - 8, 20), theme.fonts.small, c.text_faint, "right")
end

-- ------------------------------------------------------------- sidebar ---

local function thumb(app, name)
  local s = S.sprites[name]
  if s then return frame_image(name, s, 1) end
  if not S.thumbs[name] then
    local loaded = app.project:read_sprite(name)
    if loaded then
      S.thumbs[name] = lg.newImage(loaded.frames[1])
      S.thumbs[name]:setFilter("nearest", "nearest")
    else
      S.thumbs[name] = false
    end
  end
  return S.thumbs[name] or nil
end

local function sprite_menu(app, name)
  return {
    { label = "Rename…", run = function() S.dialog = { kind = "rename", old = name, name = name, fresh = true } end },
    { label = "Make a copy", run = function()
      save_now(app, name)
      local base, n = name .. "Copy", 2
      local new = base
      while app.project:has_sprite(new) do new = base .. n n = n + 1 end
      local s = app.project:read_sprite(name)
      if s and app.project:write_sprite(new, s) then refresh_names(app) art.open(app, new) end
    end },
    { label = "Use it in code", run = function()
      love.system.setClipboardText("sprite = \"" .. name .. "\"")
      app.toast("Copied sprite = \"" .. name .. "\". Paste it into an object's code.", "success")
    end },
    { separator = true },
    { label = "Delete…", run = function() S.dialog = { kind = "delete", name = name } end },
  }
end

local function sidebar(r, app)
  local c, m = theme.colors, theme.m
  ui.begin_layout(r, { gap = 2 })
  local head = ui.next(m.row)
  ui.draw_text("Sprites", head, theme.fonts.label, c.text_muted, "left", 4)
  if ui.icon_button("plus", { rect = rect.new(head.x + head.w - m.row, head.y, m.row, m.row), id = "art:new",
    tooltip = "New sprite" }) then
    art.new_sprite()
  end
  if #S.names == 0 then
    ui.space(6)
    ui.paragraph("No sprites yet. Make one with the + button, then use it in code with sprite = \"Name\".",
      { color = c.text_faint, font = theme.fonts.small })
  end
  local rh = math.floor(40 * theme.zoom)
  for _, name in ipairs(S.names) do
    local row = ui.next(rh)
    local id = ui.id("spr:" .. name)
    local hovered, _, clicked = ui.interact(id, row)
    local sel = S.current == name
    if sel then ui.draw_rect(row, theme.alpha(theme.page_color("art"), 0.2), m.radius - 2)
    elseif hovered then ui.draw_rect(row, c.surface_hover, m.radius - 2) end
    local box = rect.new(row.x + 4, row.y + 4, rh - 8, rh - 8)
    checker(box, 4)
    local img = thumb(app, name)
    if img then
      local iw, ih = img:getDimensions()
      local k = math.min(box.w / iw, box.h / ih)
      if k >= 1 then k = math.floor(k) end
      lg.setColor(1, 1, 1, 1)
      lg.draw(img, box.x + (box.w - iw * k) / 2, box.y + (box.h - ih * k) / 2, 0, k, k)
    end
    ui.draw_text(name, rect.new(row.x + rh + 4, row.y, row.w - rh - 8, row.h), sel and theme.fonts.label or theme.fonts.body,
      sel and c.text or c.text_muted, "left")
    if S.pending[name] then
      lg.setColor(c.text_faint)
      lg.circle("fill", row.x + row.w - 10, row.y + row.h / 2, 3, 12)
    end
    if hovered then ui.set_cursor("hand") ui.tooltip("Right-click to rename, copy or delete") end
    if clicked then art.open(app, name) end
    if ui.right_clicked(row, id) then ui.context_menu(sprite_menu(app, name)) end
  end
  ui.end_layout()
end

-- ------------------------------------------------------------- toolbar ---

local function toolbar(r, app, s)
  local c, m = theme.colors, theme.m
  local x = rect.copy(r)
  for _, t in ipairs(art.TOOLS) do
    local b = rect.cut_left(x, m.row)
    rect.cut_left(x, 2)
    local active = S.tool == t.id
    if ui.button("", { rect = b, icon = t.icon, id = "tool:" .. t.id, variant = active and "primary" or "ghost",
      color = theme.page_color("art"), tooltip = t.label .. " (" .. t.key:upper() .. "). " .. t.tip }) then
      S.tool = t.id
    end
  end
  rect.cut_left(x, 10)
  local function toggle(key, icon, tip)
    local b = rect.cut_left(x, m.row)
    rect.cut_left(x, 2)
    if ui.button("", { rect = b, icon = icon, id = "tog:" .. key, variant = S[key] and "primary" or "ghost",
      color = c.sky, tooltip = tip }) then
      S[key] = not S[key]
    end
  end
  if S.tool == "rect" or S.tool == "ellipse" then
    local b = rect.cut_left(x, 64 * theme.zoom)
    rect.cut_left(x, 2)
    if ui.button(S.filled and "Filled" or "Outline", { rect = b, id = "tog:filled", variant = "ghost",
      tooltip = "Draw it filled in, or just the edge. Hold Shift to keep it square." }) then
      S.filled = not S.filled
    end
  end
  toggle("mirror", "mirror", "Mirror: draw on both sides at once")
  toggle("grid", "grid", "Show the pixel grid")
  toggle("onion", "onion", "Onion skin: see the frame before, faintly")
  local right = rect.cut_right(x, 0)
  local size = rect.cut_right(x, 74 * theme.zoom)
  if ui.button("Size…", { rect = size, id = "art:size", variant = "ghost", tooltip = "Change the sprite's size" }) then
    S.dialog = { kind = "size", w = tostring(s.w), h = tostring(s.h), centre = true, fresh = true }
  end
  rect.cut_right(x, 2)
  local fit = rect.cut_right(x, m.row)
  if ui.icon_button("search", { rect = fit, id = "art:fit", tooltip = "Fit to the space (0)" }) then S.zoom = nil end
  rect.cut_right(x, 2)
  local zp = rect.cut_right(x, m.row)
  if ui.icon_button("plus", { rect = zp, id = "art:zoomin", tooltip = "Zoom in (+, or the mouse wheel)" }) then art.zoom_by(1) end
  rect.cut_right(x, 2)
  local zm = rect.cut_right(x, m.row)
  if ui.icon_button("minus", { rect = zm, id = "art:zoomout", tooltip = "Zoom out (-)" }) then art.zoom_by(-1) end
  local _ = right
end

-- -------------------------------------------------------------- frames ---

local function frames_strip(r, app, s)
  local c, m = theme.colors, theme.m
  local name = S.current
  ui.draw_rect(r, c.panel_header, m.radius)
  local inner = rect.inset(r, 8)
  local top = rect.cut_top(inner, m.row)
  rect.cut_top(inner, 6)

  -- Buttons for frames.
  local x = rect.copy(top)
  local function btn(icon, id, tip, w)
    local b = rect.cut_left(x, w or m.row)
    rect.cut_left(x, 2)
    return ui.button(w and tip or "", { rect = b, icon = icon, id = id, variant = "ghost",
      tooltip = not w and tip or nil })
  end
  if btn(S.playing and "pause" or "play", "fr:play", S.playing and "Stop (Space)" or "Play the animation (Enter)") then
    art.toggle_play()
  end
  local fps_r = rect.cut_left(x, 150 * theme.zoom)
  local fps, fch = ui.slider("art:fps", s.fps, { rect = fps_r, min = 1, max = 24, step = 1,
    label = s.fps .. " fps", label_weight = 0.38 })
  if fch then s.fps = fps changed(name) end
  rect.cut_left(x, 10)
  if btn("plus", "fr:add", "New frame") then
    s:remember("New frame")
    S.frame = s:add_frame(S.frame, false)
    changed(name)
  end
  if btn("copy", "fr:copy", "Copy this frame") then
    s:remember("Copy frame")
    S.frame = s:add_frame(S.frame, true)
    changed(name)
  end
  if btn("chevron_left", "fr:left", "Move this frame left") and S.frame > 1 then
    s:remember("Move frame")
    s:move_frame(S.frame, S.frame - 1)
    S.frame = S.frame - 1
    changed(name)
  end
  if btn("chevron_right", "fr:right", "Move this frame right") and S.frame < #s.frames then
    s:remember("Move frame")
    s:move_frame(S.frame, S.frame + 1)
    S.frame = S.frame + 1
    changed(name)
  end
  if btn("trash", "fr:del", "Delete this frame") and #s.frames > 1 then
    s:remember("Delete frame")
    s:delete_frame(S.frame)
    S.frame = math.min(S.frame, #s.frames)
    changed(name)
  end
  rect.cut_left(x, 10)

  -- Animations: named runs of frames.
  local sel_a, sel_b = S.frame, S.frame
  if S.sel_from then sel_a, sel_b = math.min(S.sel_from, S.frame), math.max(S.sel_from, S.frame) end
  for i, a in ipairs(s.animations) do
    local label = a.name .. "  " .. a.from .. (a.to ~= a.from and ("–" .. a.to) or "")
    local w = theme.fonts.small:getWidth(label) + 22
    if w > x.w then break end
    local b = rect.cut_left(x, w)
    rect.cut_left(x, 4)
    local cid = ui.id("anim:" .. i)
    local hovered, _, clicked = ui.interact(cid, b)
    local on = S.anim == a.name
    ui.draw_rect(b, on and theme.alpha(c.mint, 0.3) or (hovered and c.surface_hover or c.surface), b.h / 2)
    ui.draw_text(label, b, theme.fonts.small, on and c.text or c.text_muted, "center")
    if clicked then
      S.anim = on and nil or a.name
      S.frame, S.sel_from = a.from, a.to ~= a.from and a.to or nil
    end
    if hovered then ui.tooltip("Click to pick it. Right-click to rename or remove.") end
    if ui.right_clicked(b, cid) then
      ui.context_menu({
        { label = "Rename…", run = function() S.dialog = { kind = "anim", index = i, name = a.name, fresh = true } end },
        { label = "Use frames " .. sel_a .. "–" .. sel_b, run = function()
          s:remember("Animation") a.from, a.to = sel_a, sel_b changed(name)
        end },
        { separator = true },
        { label = "Remove", run = function() s:remember("Animation") table.remove(s.animations, i) changed(name) S.anim = nil end },
      })
    end
  end
  local add = rect.cut_left(x, math.min(x.w, 170 * theme.zoom))
  if add.w > 60 and ui.button("Animation", { rect = add, icon = "plus", id = "anim:add", variant = "ghost",
    tooltip = "Make an animation from frames " .. sel_a .. " to " .. sel_b .. " (Shift+click frames to pick several)" }) then
    S.dialog = { kind = "anim", from = sel_a, to = sel_b, name = #s.animations == 0 and "idle" or "", fresh = true }
  end

  -- The frames themselves.
  local size = math.min(inner.h, math.floor(64 * theme.zoom))
  ui.push_clip(inner)
  local playing_frame
  if S.playing then
    local a, b = s:range(S.anim)
    if not S.anim then a, b = 1, #s.frames end
    playing_frame = a + math.floor(S.play_t * s.fps) % (b - a + 1)
  end
  for i = 1, #s.frames do
    local fr = rect.new(inner.x + (i - 1) * (size + 6), inner.y, size, size)
    if fr.x > inner.x + inner.w then break end
    local id = ui.id("frame:" .. i)
    local hovered, _, clicked = ui.interact(id, fr)
    checker(fr, 4)
    local img = frame_image(name, s, i)
    local k = math.min(fr.w / s.w, fr.h / s.h)
    if k >= 1 then k = math.floor(k) end
    lg.setColor(1, 1, 1, 1)
    lg.draw(img, fr.x + (fr.w - s.w * k) / 2, fr.y + (fr.h - s.h * k) / 2, 0, k, k)
    local in_sel = i >= sel_a and i <= sel_b
    if i == S.frame then ui.draw_rect(rect.inset(fr, -2), theme.page_color("art"), 6, "line", 2.5)
    elseif in_sel then ui.draw_rect(rect.inset(fr, -2), theme.alpha(theme.page_color("art"), 0.6), 6, "line", 2)
    elseif hovered then ui.draw_rect(rect.inset(fr, -1), theme.alpha(c.text, 0.4), 5, "line", 1.5) end
    if playing_frame == i then
      lg.setColor(c.mint)
      lg.rectangle("fill", fr.x + 4, fr.y + fr.h - 5, fr.w - 8, 3, 1.5, 1.5)
    end
    if s.tiles[i] then
      ui.badge(s.tiles[i], rect.new(fr.x + 2, fr.y + 2, theme.fonts.small:getWidth(s.tiles[i]) + 10, 16), c.sunflower)
    end
    ui.draw_text(tostring(i), rect.new(fr.x, fr.y + fr.h - 18, fr.w - 4, 16), theme.fonts.small, c.text_faint, "right")
    if clicked then
      if love.keyboard.isDown("lshift", "rshift") then S.sel_from = S.sel_from or S.frame else S.sel_from = nil end
      S.frame = i
    end
    if hovered then ui.set_cursor("hand") end
  end
  ui.pop_clip()
end

-- ----------------------------------------------------------- right panel ---

local function color_panel(r, app, s)
  local c, m = theme.colors, theme.m
  local name = S.current
  ui.begin_layout(r, { gap = 6 })
  ui.label("Colours", { font = theme.fonts.label, color = c.text_muted })
  -- The two colours in use: left click draws with the first, right with the second.
  local pr = ui.next(math.floor(44 * theme.zoom))
  local big = rect.new(pr.x, pr.y, pr.h, pr.h)
  local small = rect.new(pr.x + pr.h + 6, pr.y + pr.h * 0.3, pr.h * 0.7, pr.h * 0.7)
  swatch(big, S.primary, false, ui.id("col:primary"), "Left click draws with this")
  swatch(small, S.secondary, false, ui.id("col:secondary"), "Right click draws with this")
  if ui.icon_button("swap", { rect = rect.new(small.x + small.w + 6, pr.y + (pr.h - m.row) / 2, m.row, m.row),
    id = "col:swap", tooltip = "Swap them (X)" }) then art.swap_colors() end
  ui.draw_text(hex_of(S.primary), rect.new(pr.x, pr.y, pr.w, pr.h), theme.fonts.mono_small, c.text_muted, "right")

  -- The game's colours (the same names work in code), and the project's own.
  local cols = 5
  local cell = math.floor((r.w - (cols - 1) * 6) / cols)
  local list = { CLEAR }
  local names = { "clear (rubs out)" }
  for _, n in ipairs(palette.order) do list[#list + 1] = palette.colors[n] names[#names + 1] = n end
  for _, h in ipairs(app.project.data.colors or {}) do
    local col = palette.resolve(h)
    if col then list[#list + 1] = col names[#names + 1] = h end
  end
  local rows = math.ceil((#list + 1) / cols)
  local grid = ui.next(rows * cell + (rows - 1) * 6)
  for i = 1, #list + 1 do
    local gx = grid.x + ((i - 1) % cols) * (cell + 6)
    local gy = grid.y + math.floor((i - 1) / cols) * (cell + 6)
    local cr = rect.new(gx, gy, cell, cell)
    if i <= #list then
      local col = list[i]
      local p, rclick = swatch(cr, col, same_color(col, S.primary), ui.id("pal:" .. i), names[i])
      if p then S.primary = { col[1], col[2], col[3], col[4] or 1 } end
      if rclick then S.secondary = { col[1], col[2], col[3], col[4] or 1 } end
    else
      if ui.icon_button("plus", { rect = cr, id = "pal:add", framed = true,
        tooltip = "Keep the first colour in this game's palette" }) then
        local h = hex_of(S.primary)
        if h ~= "clear" then
          app.project.data.colors = app.project.data.colors or {}
          local exists = false
          for _, v in ipairs(app.project.data.colors) do if v == h then exists = true end end
          if not exists then
            table.insert(app.project.data.colors, h)
            app.project:save()
          end
        end
      end
    end
  end

  -- Mix your own.
  if (S.primary[4] or 1) > 0 then
    local h, sat, v = to_hsv(S.primary)
    S.hue = (sat > 0.01 and v > 0.01) and h or (S.hue or h)
    local nh, c1 = ui.slider("mix:h", S.hue, { label = "Hue", min = 0, max = 359, step = 1, label_weight = 0.3,
      format = function(x) return tostring(math.floor(x)) end })
    local ns, c2 = ui.slider("mix:s", sat, { label = "Strength", min = 0, max = 1, step = 0.01, label_weight = 0.3,
      format = function(x) return math.floor(x * 100) .. "%" end })
    local nv, c3 = ui.slider("mix:v", v, { label = "Light", min = 0, max = 1, step = 0.01, label_weight = 0.3,
      format = function(x) return math.floor(x * 100) .. "%" end })
    if c1 or c2 or c3 then
      S.hue = nh
      S.primary = from_hsv(math.min(359.9, nh), ns, nv)
    end
  end

  -- A live preview, at the size the game draws it.
  ui.space(6)
  ui.label("Preview", { font = theme.fonts.label, color = c.text_muted })
  local pv = ui.next(math.floor(96 * theme.zoom))
  ui.draw_rect(pv, palette.colors.navy, m.radius - 2)
  local a, b = s:range(S.anim)
  if not S.anim then a, b = 1, #s.frames end
  local fi = a + math.floor(love.timer.getTime() * s.fps) % (b - a + 1)
  local img = frame_image(name, s, fi)
  local k = math.max(1, math.floor(math.min((pv.w - 16) / s.w, (pv.h - 16) / s.h, 4)))
  lg.setColor(1, 1, 1, 1)
  lg.draw(img, math.floor(pv.x + (pv.w - s.w * k) / 2), math.floor(pv.y + (pv.h - s.h * k) / 2), 0, k, k)
  ui.draw_text(S.anim or (#s.frames > 1 and "all frames" or "1 frame"), rect.new(pv.x, pv.y + pv.h - 20, pv.w - 8, 18),
    theme.fonts.small, palette.colors.silver, "right")

  -- What the game needs to know.
  ui.space(6)
  ui.label("For the game", { font = theme.fonts.label, color = c.text_muted })
  local hb = s.hitbox
  local hrow = ui.row({ 1, "28" })
  ui.draw_text("Hitbox " .. hb.w .. "×" .. hb.h .. (hb.x ~= 0 or hb.y ~= 0 and (" at " .. hb.x .. "," .. hb.y) or ""),
    hrow[1], theme.fonts.body, c.text_muted, "left")
  if ui.icon_button("hitbox", { rect = hrow[2], id = "hb:edit", active = S.tool == "hitbox",
    tooltip = "Drag on the sprite to set the hitbox (H)" }) then
    S.tool = "hitbox"
  end
  local kind_index = 1
  for i, k in ipairs(TILE_KINDS) do if k and s.tiles[S.frame] == k then kind_index = i end end
  local ki, kch = ui.dropdown("tile:kind", kind_index, TILE_NAMES, { label = "Frame " .. S.frame, label_weight = 0.35 })
  if kch then
    s:remember("Tile kind")
    s.tiles[S.frame] = TILE_KINDS[ki] or nil
    changed(name)
  end
  ui.end_layout()
end

-- ------------------------------------------------------------- dialogs ---

local function name_problem(app, n, except)
  if n == "" then return "Give it a name" end
  if not project_mod.valid_name(n) then return "Use letters, numbers and _ only, starting with a letter" end
  if n ~= except and app.project:has_sprite(n) then return "There's already one called " .. n end
end

local function enter_pressed()
  for _, ev in ipairs(ui.input.keys) do if ev.key == "return" or ev.key == "kpenter" then return true end end
  return false
end

local function dialogs(app)
  local d = S.dialog
  if not d then return end
  local c = theme.colors
  local s = sprite(app)
  local function close_all() S.dialog = nil end
  if d.kind == "new" then
    local open = ui.modal("art:new", true, { title = "New sprite", width = 460, height = 262 }, function(r, close)
      ui.begin_layout(r)
      if d.fresh then ui.set_focus(ui.id("name")) d.fresh = false end
      local n, _, sub = ui.text_input("name", d.name, { placeholder = "A name, like Hero or Coin", max_len = 40 })
      d.name = n:gsub("%s", "_")
      local problem = name_problem(app, d.name)
      ui.label(problem and d.name ~= "" and problem or "Use it in code with sprite = \"" .. (d.name ~= "" and d.name or "…") .. "\"",
        { font = theme.fonts.small, color = problem and d.name ~= "" and c.danger or c.text_faint })
      ui.label("Size", { font = theme.fonts.label })
      local row = ui.row({ 1, 1, 1, 1, 1, 1 })
      for i, sz in ipairs(SIZES) do
        if ui.button(sz[1] .. "×" .. sz[2], { rect = row[i], id = "sz:" .. i,
          variant = d.size == i and "primary" or "default", color = theme.page_color("art") }) then d.size = i end
      end
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "new:cancel" }) then close() close_all() end
      local ok = not problem
      if ui.button("Make it", { rect = cols[3], variant = "primary", color = theme.page_color("art"), id = "new:ok",
        disabled = not ok }) or (ok and (sub or enter_pressed())) then
        close()
        close_all()
        local sz = SIZES[d.size]
        local made, err = app.project:add_sprite(d.name, sz[1], sz[2])
        if made then
          refresh_names(app)
          art.open(app, d.name)
          app.toast("Made " .. d.name .. ". Use it with sprite = \"" .. d.name .. "\"", "success")
        else
          app.toast("Couldn't make it: " .. tostring(err), "danger")
        end
      end
      ui.end_layout()
    end)
    if not open then close_all() end
  elseif d.kind == "rename" then
    local open = ui.modal("art:rename", true, { title = "Rename " .. d.old, width = 440, height = 220 }, function(r, close)
      ui.begin_layout(r)
      if d.fresh then ui.set_focus(ui.id("name")) d.fresh = false end
      local n, _, sub = ui.text_input("name", d.name, { max_len = 40 })
      d.name = n:gsub("%s", "_")
      local problem = name_problem(app, d.name, d.old)
      ui.label(problem or "Code that says sprite = \"" .. d.old .. "\" will need the new name.",
        { font = theme.fonts.small, color = problem and c.danger or c.text_faint })
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "ren:cancel" }) then close() close_all() end
      local ok = not problem and d.name ~= d.old
      if ui.button("Rename", { rect = cols[3], variant = "primary", color = theme.page_color("art"), id = "ren:ok",
        disabled = not ok }) or (ok and (sub or enter_pressed())) then
        close()
        close_all()
        save_now(app, d.old)
        local done, err = app.project:rename_sprite(d.old, d.name)
        if done then
          S.sprites[d.name], S.sprites[d.old] = S.sprites[d.old], nil
          S.images[d.name], S.images[d.old] = S.images[d.old], nil
          if S.current == d.old then S.current = d.name end
          refresh_names(app)
          require("app.pages.play").art_saved(app)
        else
          app.toast("Couldn't rename it: " .. tostring(err), "danger")
        end
      end
      ui.end_layout()
    end)
    if not open then close_all() end
  elseif d.kind == "delete" then
    local open = ui.modal("art:delete", true, { title = "Delete " .. d.name .. "?", width = 440, height = 200 }, function(r, close)
      ui.begin_layout(r)
      ui.paragraph("Its frames go too. Things that use it will show their usual shape instead.")
      ui.space(theme.m.pad)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "del:cancel" }) then close() close_all() end
      if ui.button("Delete", { rect = cols[3], variant = "danger", id = "del:ok" }) then
        close()
        close_all()
        S.pending[d.name], S.sprites[d.name], S.images[d.name], S.thumbs[d.name] = nil, nil, nil, nil
        app.project:delete_sprite(d.name)
        refresh_names(app)
        if S.current == d.name then S.current = S.names[1] S.frame = 1 S.zoom = nil end
        require("app.pages.play").art_saved(app)
      end
      ui.end_layout()
    end)
    if not open then close_all() end
  elseif d.kind == "size" and s then
    local open = ui.modal("art:size", true, { title = "Sprite size", width = 420, height = 260 }, function(r, close)
      ui.begin_layout(r)
      local row = ui.row({ 1, "20", 1 })
      local wt, _, sub1 = ui.text_input("w", d.w, { rect = row[1], max_len = 3 })
      d.w = wt:gsub("%D", "")
      ui.draw_text("×", row[2], theme.fonts.body, c.text_muted, "center")
      local ht, _, sub2 = ui.text_input("h", d.h, { rect = row[3], max_len = 3 })
      d.h = ht:gsub("%D", "")
      local sub = sub1 or sub2
      d.centre = ui.toggle("Keep the drawing in the middle", d.centre)
      local w, h = tonumber(d.w), tonumber(d.h)
      local ok = w and h and w >= 1 and h >= 1 and w <= Sprite.MAX_SIZE and h <= Sprite.MAX_SIZE
      ui.label(ok and "Pixels outside the new size are cut off." or ("From 1 to " .. Sprite.MAX_SIZE .. " pixels each way"),
        { font = theme.fonts.small, color = ok and c.text_faint or c.danger })
      ui.space(6)
      local cols = ui.row({ 1, "110", "120" })
      if ui.button("Cancel", { rect = cols[2], id = "size:cancel" }) then close() close_all() end
      if ui.button("Change", { rect = cols[3], variant = "primary", color = theme.page_color("art"), id = "size:ok",
        disabled = not ok }) or (ok and (sub or enter_pressed())) then
        close()
        close_all()
        s:remember("Size")
        s:resize(w, h, d.centre)
        S.images[S.current] = nil
        S.zoom = nil
        changed(S.current)
      end
      ui.end_layout()
    end)
    if not open then close_all() end
  elseif d.kind == "anim" and s then
    local open = ui.modal("art:anim", true, { title = d.index and "Rename animation" or "New animation", width = 440, height = 230 },
      function(r, close)
        ui.begin_layout(r)
        if d.fresh then ui.set_focus(ui.id("name")) d.fresh = false end
        local n, _, sub = ui.text_input("name", d.name, { placeholder = "idle, run, jump…", max_len = 24 })
        d.name = n:gsub("%s", "_")
        local ok = d.name:match("^[%a_][%w_]*$") ~= nil
        ui.label(d.index and "Code that uses the old name will need this one." or
          ("Frames " .. d.from .. " to " .. d.to .. ". Play it with anim = \"" .. (d.name ~= "" and d.name or "…") .. "\""),
          { font = theme.fonts.small, color = c.text_faint })
        ui.space(theme.m.pad)
        local cols = ui.row({ 1, "110", "120" })
        if ui.button("Cancel", { rect = cols[2], id = "anim:cancel" }) then close() close_all() end
        if ui.button(d.index and "Rename" or "Make it", { rect = cols[3], variant = "primary", color = theme.page_color("art"),
          id = "anim:ok", disabled = not ok }) or (ok and (sub or enter_pressed())) then
          close()
          close_all()
          s:remember("Animation")
          if d.index then s.animations[d.index].name = d.name
          else s.animations[#s.animations + 1] = { name = d.name, from = d.from, to = d.to } end
          S.anim = d.name
          changed(S.current)
        end
        ui.end_layout()
      end)
    if not open then close_all() end
  end
end

function art.new_sprite()
  S.dialog = { kind = "new", name = "", size = 2, fresh = true }
end

-- ------------------------------------------------------------------ page ---

function art.draw(r, app)
  if not art.ensure(app) then return end
  local c, m = theme.colors, theme.m
  local inner = rect.inset(r, m.pad)
  local side = rect.cut_left(inner, math.floor(math.min(220 * theme.zoom, inner.w * 0.2)))
  rect.cut_left(inner, m.gap)
  local right = rect.cut_right(inner, math.floor(math.min(250 * theme.zoom, inner.w * 0.26)))
  rect.cut_right(inner, m.gap)

  ui.draw_rect(side, c.panel_header, m.radius)
  ui.push_clip(side)
  sidebar(rect.inset(side, 8), app)
  ui.pop_clip()

  if S.current and not app.project:has_sprite(S.current) then S.current = S.names[1] end
  local s = sprite(app)
  if not s then
    ui.begin_layout(rect.center(inner, math.min(inner.w, 420 * theme.zoom), 220 * theme.zoom))
    ui.icon("art", ui.current_layout().r.x + ui.current_layout().r.w / 2, ui.current_layout().y + 24, 40, theme.page_color("art"))
    ui.space(56)
    ui.label("Draw your first sprite", { font = theme.fonts.title, align = "center" })
    ui.paragraph("Sprites are the pictures for the things in your game: a hero, a coin, a tree.", { align = "center" })
    ui.space(8)
    local row = ui.row({ 1, "180", 1 })
    if ui.button("New sprite", { rect = row[2], icon = "plus", variant = "primary", color = theme.page_color("art"),
      id = "art:first" }) then art.new_sprite() end
    ui.end_layout()
    dialogs(app)
    return
  end
  S.frame = math.max(1, math.min(#s.frames, S.frame))

  local bar = rect.cut_top(inner, m.row)
  rect.cut_top(inner, m.gap)
  local strip = rect.cut_bottom(inner, math.floor(116 * theme.zoom))
  rect.cut_bottom(inner, m.gap)
  toolbar(bar, app, s)
  ui.draw_rect(inner, theme.mix(c.window, c.panel, 0.4), m.radius)
  canvas(inner, app, s)
  frames_strip(strip, app, s)

  ui.draw_rect(right, c.panel_header, m.radius)
  ui.push_clip(right)
  color_panel(rect.inset(right, 10), app, s)
  ui.pop_clip()
  dialogs(app)
end

return art
