-- LuNooka's immediate-mode UI toolkit.
--
-- Every frame, the app draws its whole interface by calling functions like
-- ui.button("Save"). Each call draws the widget and returns what happened
-- to it (clicked, changed…). There's no widget tree to keep in sync.
--
--   ui.begin_frame(dt)
--   if ui.button("Play", { rect = r }) then start() end
--   ui.end_frame()
--
-- How clicks find the right widget: every widget the mouse is over says so
-- with ui.interact; the one drawn last (the topmost) wins, and gets the
-- hover next frame. Popups are drawn last (ui.overlay), so they win.
local rect = require("ui.rect")
local theme = require("ui.theme")

local lg = love.graphics

local ui = { rect = rect, theme = theme }

ui.input = {
  mx = 0, my = 0,
  down = {}, pressed = {}, released = {},
  presses = 1,            -- 2 for a double click, 3 for a triple
  press_x = 0, press_y = 0,
  wheel_x = 0, wheel_y = 0,
  text = "",              -- typed text this frame
  keys = {},              -- key presses for the focused widget: { key, ctrl, shift, alt }
}
local input = ui.input

ui.time, ui.dt = 0, 0
ui.hot, ui.hot_prev = nil, nil    -- the widget under the mouse (this frame, last frame)
ui.active = nil                   -- the widget the mouse button went down on
ui.focus = nil                    -- the widget that gets typing

local states = {}
local id_stack = {}
local clip_stack = {}
local overlays = {}
local layouts = {}
local cursor_wanted, cursor_now
local tooltip = { id = nil, time = 0, text = nil }
local last_id
local focus_claimed
local pressed_id

-- ------------------------------------------------------------- input ---

-- Mouse buttons are queued and handed out at the start of each frame, so
-- that a click always lands on what's under the mouse (even when the mouse
-- only just got there), and a very quick click still counts as a press
-- followed by a release.
local mouse_queue = {}
local prev_mx, prev_my

function ui.mousepressed(x, y, button, presses)
  mouse_queue[#mouse_queue + 1] = { "press", x, y, button, presses or 1 }
end

function ui.mousereleased(x, y, button)
  mouse_queue[#mouse_queue + 1] = { "release", x, y, button }
end

local function apply_mouse_events()
  local pressed_now = false
  while #mouse_queue > 0 do
    local ev = mouse_queue[1]
    if ev[1] == "press" then
      if pressed_now then break end
      -- Let the hover catch up with a mouse that just moved.
      if not ev.waited and (ev[2] ~= prev_mx or ev[3] ~= prev_my) then
        ev.waited = true
        break
      end
      input.pressed[ev[4]] = true
      input.down[ev[4]] = true
      input.presses = ev[5]
      input.press_x, input.press_y = ev[2], ev[3]
      pressed_now = true
    else
      if pressed_now then break end
      input.released[ev[4]] = true
      input.down[ev[4]] = false
    end
    table.remove(mouse_queue, 1)
  end
end

function ui.mousemoved(x, y)
  input.mx, input.my = x, y
end

function ui.wheelmoved(x, y)
  input.wheel_x, input.wheel_y = input.wheel_x + x, input.wheel_y + y
end

function ui.textinput(text)
  input.text = input.text .. text
end

-- A key for the focused widget (the app decides which keys reach here).
function ui.key(ev)
  input.keys[#input.keys + 1] = ev
end

-- The next key for the focused widget, or nil.
function ui.pop_key()
  return table.remove(input.keys, 1)
end

-- ------------------------------------------------------------- frame ---

function ui.begin_frame(dt)
  ui.dt = dt
  -- Whether a dialog was showing last frame (the app sends it the keys).
  ui.modal_open = ui.modal_seen or false
  ui.modal_seen = false
  ui.time = ui.time + dt
  input.mx, input.my = love.mouse.getPosition()
  apply_mouse_events()
  prev_mx, prev_my = input.mx, input.my
  ui.hot = nil
  cursor_wanted = nil
  focus_claimed = false
  pressed_id = nil
  id_stack = {}
  clip_stack = {}
  layouts = {}
  last_id = nil
end

function ui.end_frame()
  -- Popups, menus and tooltips on top of everything.
  local queue = overlays
  overlays = {}
  for _, fn in ipairs(queue) do
    lg.setScissor()
    clip_stack = {}
    fn()
  end
  -- More overlays may have been queued by overlays; draw those too.
  while #overlays > 0 do
    queue = overlays
    overlays = {}
    for _, fn in ipairs(queue) do fn() end
  end
  ui.draw_tooltip()
  lg.setScissor()

  -- A click anywhere else takes the focus away from a text box.
  if input.pressed[1] and ui.focus and not focus_claimed and pressed_id ~= ui.focus then
    ui.focus = nil
  end
  ui.hot_prev = ui.hot
  if input.released[1] then ui.active = nil end
  if not input.down[1] and ui.active and not love.mouse.isDown(1) then ui.active = nil end

  input.pressed, input.released = {}, {}
  input.wheel_x, input.wheel_y = 0, 0
  input.text = ""
  input.keys = {}

  if cursor_wanted ~= cursor_now then
    cursor_now = cursor_wanted
    if love.mouse.isCursorSupported() then
      local ok, cur = pcall(love.mouse.getSystemCursor, cursor_now or "arrow")
      love.mouse.setCursor(ok and cur or nil)
    end
  end
end

-- ---------------------------------------------------------------- ids ---

function ui.push_id(name) id_stack[#id_stack + 1] = tostring(name) end
function ui.pop_id() id_stack[#id_stack] = nil end

-- A widget id from a name, unique within the current push_id scope.
function ui.id(name)
  if #id_stack == 0 then return tostring(name) end
  return table.concat(id_stack, "/") .. "/" .. tostring(name)
end

-- State kept between frames for a widget. init is a table or a function.
function ui.state(id, init)
  local s = states[id]
  if not s then
    s = type(init) == "function" and init() or init or {}
    states[id] = s
  end
  return s
end

function ui.forget(id) states[id] = nil end

-- ----------------------------------------------------------- clipping ---

function ui.current_clip() return clip_stack[#clip_stack] end

function ui.push_clip(r)
  local cur = clip_stack[#clip_stack]
  local c = cur and rect.intersect(cur, r) or rect.copy(r)
  clip_stack[#clip_stack + 1] = c
  lg.setScissor(c.x, c.y, math.max(0, c.w), math.max(0, c.h))
end

function ui.pop_clip()
  clip_stack[#clip_stack] = nil
  local c = clip_stack[#clip_stack]
  if c then lg.setScissor(c.x, c.y, c.w, c.h) else lg.setScissor() end
end

-- True if the mouse is over r and r isn't clipped away there.
function ui.mouse_in(r)
  if not rect.contains(r, input.mx, input.my) then return false end
  local c = clip_stack[#clip_stack]
  return not c or rect.contains(c, input.mx, input.my)
end

-- -------------------------------------------------------- interaction ---

-- The heart of every widget. Returns hovered, pressed, clicked, held.
--   pressed: the mouse button went down on it this frame
--   clicked: it was pressed and released on it
--   held:    the button is still down after pressing it
function ui.interact(id, r, button)
  button = button or 1
  last_id = id
  local inside = ui.mouse_in(r)
  if inside then ui.hot = id end
  local hovered = inside and ui.hot_prev == id and (ui.active == nil or ui.active == id)
  local pressed = hovered and input.pressed[button] == true
  if pressed then
    ui.active = id
    pressed_id = id
  end
  local clicked = ui.active == id and input.released[button] == true and inside and ui.hot_prev == id
  local held = ui.active == id and input.down[button] == true
  return hovered, pressed, clicked, held
end

-- True when r was right-clicked (and it's the topmost thing there).
function ui.right_clicked(r, id)
  id = id or last_id
  return input.pressed[2] == true and ui.mouse_in(r) and ui.hot_prev == id
end

-- Makes r solid: nothing drawn earlier underneath it can be hovered.
function ui.block(r, id)
  ui.interact(id or ("block:" .. r.x .. ":" .. r.y), r)
end

-- True if nothing else is on top of the mouse inside r (for wheels).
function ui.hoverable(r)
  return ui.mouse_in(r)
end

function ui.set_focus(id)
  ui.focus = id
  focus_claimed = true
end

-- A focused widget calls this every frame it's drawn.
function ui.keep_focus(id)
  if ui.focus == id then focus_claimed = focus_claimed or (pressed_id == id) end
end

function ui.drag_distance()
  local dx, dy = input.mx - input.press_x, input.my - input.press_y
  return math.sqrt(dx * dx + dy * dy)
end

function ui.set_cursor(name) cursor_wanted = name end

-- The id of the widget handled most recently (for ui.tooltip).
function ui.last() return last_id end
function ui.set_last(id) last_id = id end

-- ----------------------------------------------------------- overlays ---

-- Draws fn on top of everything, after the rest of the frame.
function ui.overlay(fn) overlays[#overlays + 1] = fn end

-- ----------------------------------------------------------- tooltips ---

-- Shows `text` when the mouse rests on the last widget.
function ui.tooltip(text, id)
  id = id or last_id
  if not text or not id or ui.hot_prev ~= id or ui.active then return end
  if tooltip.id ~= id then
    tooltip.id, tooltip.time = id, 0
  end
  tooltip.seen = true
  tooltip.text = text
end

function ui.draw_tooltip()
  -- No tooltips over an open menu.
  if ui.menu_open and ui.menu_open() then tooltip.seen = false end
  if not tooltip.seen then
    tooltip.id, tooltip.time, tooltip.text = nil, 0, nil
    return
  end
  tooltip.seen = false
  tooltip.time = tooltip.time + ui.dt
  if tooltip.time < 0.45 or not tooltip.text then return end
  local c, m = theme.colors, theme.m
  local f = theme.fonts.small
  local maxw = 320
  local w = math.min(maxw, f:getWidth(tooltip.text)) + m.pad * 2
  local _, lines = f:getWrap(tooltip.text, maxw)
  local h = #lines * f:getHeight() + m.gap * 2
  local sw, sh = lg.getDimensions()
  local x = math.min(input.mx + 14, sw - w - 6)
  local y = input.my + 22
  if y + h > sh - 6 then y = input.my - h - 10 end
  local r = rect.new(x, y, w, h)
  ui.draw_shadow(r, m.radius)
  ui.draw_rect(r, c.surface_active, m.radius - 2)
  lg.setFont(f)
  lg.setColor(c.text)
  lg.printf(tooltip.text, x + m.pad, y + m.gap, maxw)
end

-- ------------------------------------------------------------- layout ---

-- Simple top-to-bottom layout inside r:
--   ui.begin_layout(r)
--   ui.label("Name")         -- each widget takes the next row
--   local cols = ui.row({ 1, "100" })
--   ui.end_layout()
function ui.begin_layout(r, opts)
  layouts[#layouts + 1] = { r = rect.copy(r), y = r.y, gap = (opts and opts.gap) or theme.m.gap }
end

function ui.current_layout() return layouts[#layouts] end

-- The next h pixels of the current layout.
function ui.next(h)
  local l = layouts[#layouts]
  if not l then error("ui.next outside a layout") end
  local r = rect.new(l.r.x, l.y, l.r.w, h)
  l.y = l.y + h + l.gap
  return r
end

function ui.space(h)
  local l = layouts[#layouts]
  if l then l.y = l.y + h end
end

-- A row of columns (see rect.columns for weights).
function ui.row(weights, h)
  return rect.columns(ui.next(h or theme.m.row), weights, theme.m.gap)
end

-- Ends the layout; returns how much height it used.
function ui.end_layout()
  local l = table.remove(layouts)
  return l and (l.y - l.r.y) or 0
end

-- ------------------------------------------------------------ drawing ---

function ui.draw_rect(r, color, radius, mode, line_width)
  if not color then return end
  lg.setColor(color)
  radius = radius or 0
  if mode == "line" then
    lg.setLineWidth(line_width or 1)
    lg.rectangle("line", r.x + 0.5, r.y + 0.5, r.w - 1, r.h - 1, radius, radius)
  else
    lg.rectangle("fill", r.x, r.y, r.w, r.h, radius, radius)
  end
end

-- A soft shadow under floating things (menus, dialogs).
function ui.draw_shadow(r, radius)
  local c = theme.colors.shadow
  for i = 3, 1, -1 do
    lg.setColor(c[1], c[2], c[3], (c[4] or 0.4) * 0.35)
    lg.rectangle("fill", r.x - i, r.y - i + 3, r.w + i * 2, r.h + i * 2, (radius or 0) + i, (radius or 0) + i)
  end
end

-- Text shortened with "…" to fit width w.
function ui.fit_text(font, text, w)
  text = tostring(text or "")
  if font:getWidth(text) <= w then return text end
  local utf8 = require("utf8")
  local n = utf8.len(text) or #text
  while n > 0 do
    local cut = text:sub(1, (utf8.offset(text, n + 1) or (#text + 1)) - 1) .. "…"
    if font:getWidth(cut) <= w then return cut end
    n = n - 1
  end
  return "…"
end

-- One line of text in r, vertically centred. align: left, center, right.
function ui.draw_text(text, r, font, color, align, pad)
  font = font or theme.fonts.body
  pad = pad or 0
  lg.setFont(font)
  lg.setColor(color or theme.colors.text)
  local avail = r.w - pad * 2
  local s = ui.fit_text(font, text, avail)
  local tw = font:getWidth(s)
  local x = r.x + pad
  if align == "center" then x = r.x + (r.w - tw) / 2
  elseif align == "right" then x = r.x + r.w - pad - tw end
  local y = r.y + (r.h - font:getHeight()) / 2
  lg.print(s, math.floor(x + 0.5), math.floor(y + 0.5))
end

-- A smoothly moving number, for little animations.
function ui.anim(id, target, speed)
  local s = ui.state("anim:" .. id, { v = target })
  s.v = s.v + (target - s.v) * math.min(1, ui.dt * (speed or 14))
  if math.abs(target - s.v) < 0.001 then s.v = target end
  return s.v
end

-- Widgets live in their own files and add themselves to ui.
require("ui.icons")(ui)
require("ui.widgets")(ui)
require("ui.scroll")(ui)
require("ui.menus")(ui)
require("ui.modal")(ui)

return ui
