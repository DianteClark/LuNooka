-- The everyday widgets: labels, buttons, toggles, tabs, text boxes,
-- drop-downs and sliders. Each takes an options table; opts.rect places it
-- exactly, otherwise it takes the next row of the current layout.
local rect = require("ui.rect")
local Edit = require("ui.textedit")
local utf8 = require("utf8")

local lg = love.graphics

return function(ui)
  local theme = ui.theme
  local input = ui.input
  local function C() return theme.colors end
  local function M() return theme.m end

  local function place(opts, h)
    return (opts and opts.rect) or ui.next(h or M().row)
  end

  -- Splits off a label column when opts.label is set; returns the control rect.
  local function with_label(r, opts)
    if not (opts and opts.label) then return r end
    local cols = rect.columns(r, { opts.label_weight or 0.4, 1 - (opts.label_weight or 0.4) }, M().gap)
    ui.draw_text(opts.label, cols[1], theme.fonts.body, C().text_muted, "left")
    return cols[2]
  end

  -- ------------------------------------------------------------- text ---

  function ui.label(text, opts)
    opts = opts or {}
    local font = opts.font or theme.fonts.label
    local r = place(opts, font:getHeight() + 4)
    ui.draw_text(text, r, font, opts.color or C().text, opts.align or "left")
    return r
  end

  -- Text that wraps onto as many lines as it needs.
  function ui.paragraph(text, opts)
    opts = opts or {}
    local font = opts.font or theme.fonts.body
    local l = ui.current_layout()
    local w = opts.width or (l and l.r.w) or 300
    local _, lines = font:getWrap(text, w)
    local lh = font:getHeight() * (opts.line_height or 1.25)
    local r = opts.rect or ui.next(math.ceil(#lines * lh))
    lg.setFont(font)
    lg.setColor(opts.color or C().text_muted)
    for i, line in ipairs(lines) do
      local tw = font:getWidth(line)
      local x = r.x
      if opts.align == "center" then x = r.x + (r.w - tw) / 2 end
      lg.print(line, math.floor(x), math.floor(r.y + (i - 1) * lh))
    end
    return r
  end

  function ui.separator(opts)
    local r = place(opts, 9)
    lg.setColor(C().border)
    lg.setLineWidth(1)
    lg.line(r.x, math.floor(r.y + r.h / 2) + 0.5, r.x + r.w, math.floor(r.y + r.h / 2) + 0.5)
  end

  -- A little rounded tag, e.g. a preset name.
  function ui.badge(text, r, color, font)
    font = font or theme.fonts.small
    color = color or C().accent
    ui.draw_rect(r, theme.alpha(color, 0.18), r.h / 2)
    ui.draw_text(text, r, font, color, "center")
  end

  -- ---------------------------------------------------------- buttons ---

  -- variant: "default" | "primary" | "ghost" | "danger" | "subtle"
  -- opts: rect, id, icon, disabled, font, tooltip, color (primary colour),
  --       active (looks pressed in), align
  function ui.button(label, opts)
    opts = opts or {}
    local r = place(opts)
    local id = ui.id(opts.id or label)
    local hovered, pressed, clicked = ui.interact(id, r)
    local c, m = C(), M()
    local disabled = opts.disabled
    local variant = opts.variant or "default"
    local base = opts.color or c.accent
    local fill, text_col, border
    if variant == "primary" or variant == "danger" then
      if variant == "danger" then base = c.danger end
      fill = base
      text_col = c.on_accent
      if hovered then fill = theme.mix(base, { 1, 1, 1, 1 }, 0.12) end
      if ui.active == id and hovered then fill = theme.mix(base, { 0, 0, 0, 1 }, 0.12) end
    elseif variant == "ghost" or variant == "subtle" then
      fill = hovered and c.surface_hover or nil
      text_col = variant == "subtle" and c.text_muted or c.text
      if hovered then text_col = c.text end
    else
      fill = hovered and c.surface_hover or c.surface
      if opts.active then fill = theme.alpha(base, 0.22) end
      text_col = c.text
      border = opts.active and base or nil
    end
    if disabled then
      fill = fill and theme.alpha(fill, 0.45)
      text_col = c.text_faint
    end
    ui.draw_rect(r, fill, m.radius)
    if border then ui.draw_rect(r, border, m.radius, "line", 1.5) end
    local font = opts.font or theme.fonts.label
    if opts.icon then
      local isz = math.floor(font:getHeight() * 1.05)
      if label and label ~= "" then
        local tw = font:getWidth(label)
        local total = isz + m.gap + tw
        local x = opts.align == "left" and (r.x + m.pad) or (r.x + (r.w - total) / 2)
        ui.icon(opts.icon, x + isz / 2, r.y + r.h / 2, isz, opts.icon_color or text_col)
        ui.draw_text(label, rect.new(x + isz + m.gap, r.y, r.w - (x - r.x) - isz - m.gap, r.h), font, text_col, "left")
      else
        ui.icon(opts.icon, r.x + r.w / 2, r.y + r.h / 2, opts.icon_size or isz, opts.icon_color or text_col)
      end
    else
      ui.draw_text(label, r, font, text_col, opts.align or "center", opts.align == "left" and m.pad or 0)
    end
    if hovered and not disabled then ui.set_cursor("hand") end
    if opts.tooltip then ui.tooltip(opts.tooltip, id) end
    return clicked and not disabled, hovered
  end

  -- A square button with just an icon (tooltip strongly recommended).
  function ui.icon_button(icon, opts)
    opts = opts or {}
    opts.icon = icon
    opts.variant = opts.variant or (opts.framed and "default" or "ghost")
    opts.id = opts.id or ("icon:" .. icon)
    return ui.button(opts.label or "", opts)
  end

  -- -------------------------------------------------------- toggles ---

  -- An on/off switch with a label. Returns value, changed.
  function ui.toggle(label, value, opts)
    opts = opts or {}
    local r = place(opts)
    local id = ui.id(opts.id or ("toggle:" .. label))
    local hovered, _, clicked = ui.interact(id, r)
    local c, m = C(), M()
    local sw, sh = math.floor(m.row * 1.25), math.floor(m.row * 0.62)
    local track = rect.new(r.x + r.w - sw, r.y + (r.h - sh) / 2, sw, sh)
    local t = ui.anim(id, value and 1 or 0, 18)
    ui.draw_rect(track, theme.mix(c.surface_active, opts.color or c.teal, t), sh / 2)
    lg.setColor(value and c.on_accent or c.text_muted)
    lg.circle("fill", track.x + sh / 2 + t * (sw - sh), track.y + sh / 2, sh / 2 - 3, 24)
    ui.draw_text(label, rect.new(r.x, r.y, r.w - sw - m.gap, r.h), theme.fonts.body,
      hovered and c.text or c.text_muted, "left")
    if hovered then ui.set_cursor("hand") end
    if opts.tooltip then ui.tooltip(opts.tooltip, id) end
    if clicked then return not value, true end
    return value, false
  end

  -- ----------------------------------------------------------- tabs ---

  -- A row of pill tabs. Returns the selected index, changed.
  function ui.tabs(name, labels, selected, opts)
    opts = opts or {}
    local r = place(opts)
    local id = ui.id(name)
    local c, m = C(), M()
    ui.draw_rect(r, c.surface, m.radius)
    local weights = {}
    for i = 1, #labels do weights[i] = 1 end
    local cols = rect.columns(rect.inset(r, 3), weights, 2)
    local changed = false
    for i, label in ipairs(labels) do
      local hovered, _, clicked = ui.interact(id .. "#" .. i, cols[i])
      if clicked and i ~= selected then selected, changed = i, true end
      if hovered then ui.set_cursor("hand") end
      if i == selected then ui.draw_rect(cols[i], opts.color or c.accent, m.radius - 3)
      elseif hovered then ui.draw_rect(cols[i], c.surface_hover, m.radius - 3) end
      ui.draw_text(label, cols[i], theme.fonts.label, i == selected and c.on_accent or c.text_muted, "center")
    end
    return selected, changed
  end

  -- ------------------------------------------------------ text input ---

  -- A one-line text box. Returns text, changed, submitted (Enter).
  -- opts: rect, label, placeholder, max_len, font, select_on_focus
  function ui.text_input(name, text, opts)
    opts = opts or {}
    text = tostring(text or "")
    local id = ui.id(name)
    local r = with_label(place(opts), opts)
    local s = ui.state(id, function() return { edit = Edit.new(text), scroll = 0, blink = 0 } end)
    local e = s.edit
    local focused = ui.focus == id
    if not focused and e.text ~= text then e:set(text) end
    local font = opts.font or theme.fonts.body
    local c, m = C(), M()
    local hovered, pressed = ui.interact(id, r)
    if hovered then ui.set_cursor("ibeam") end
    local inner = rect.inset(r, m.pad * 0.75, 0)

    local function pos_at(px)
      local rel = px - inner.x + s.scroll
      local best, best_d = 0, math.huge
      for i = 0, e:length() do
        local d = math.abs(font:getWidth(e:before(i)) - rel)
        if d < best_d then best, best_d = i, d else break end
      end
      return best
    end

    if pressed then
      if not focused then
        ui.set_focus(id)
        focused = true
        if opts.select_on_focus then e:select_all() s.selected_on_focus = true end
      end
      if not s.selected_on_focus then
        local pos = pos_at(input.mx)
        if input.presses == 2 then e:select_word(pos)
        elseif input.presses >= 3 then e:select_all()
        else
          e.cursor = pos
          if not love.keyboard.isDown("lshift", "rshift") then e.anchor = pos end
        end
      end
      s.selected_on_focus = false
      s.blink = 0
    elseif focused and ui.active == id and input.down[1] and input.presses == 1 then
      e.cursor = pos_at(input.mx) -- drag to select
    end

    local changed, submitted = false, false
    if focused then
      if #input.text > 0 then
        e:insert(input.text, opts.max_len)
        changed = true
        s.blink = 0
      end
      local key = ui.pop_key()
      while key do
        local k = key.key
        s.blink = 0
        if k == "backspace" then e:backspace(key.ctrl) changed = true
        elseif k == "delete" then e:delete(key.ctrl) changed = true
        elseif k == "left" or k == "right" then e:move(k, key.shift, key.ctrl)
        elseif k == "home" or k == "end" then e:move(k, key.shift)
        elseif key.ctrl and k == "a" then e:select_all()
        elseif key.ctrl and (k == "c" or k == "x") then
          if e:has_selection() then
            love.system.setClipboardText(e:selected_text())
            if k == "x" then e:delete_selection() changed = true end
          end
        elseif key.ctrl and k == "v" then
          e:insert(love.system.getClipboardText() or "", opts.max_len)
          changed = true
        elseif k == "return" or k == "kpenter" then submitted = true
        elseif k == "escape" then
          ui.focus = nil
          focused = false
        end
        key = ui.pop_key()
      end
    end

    -- Draw
    ui.draw_rect(r, focused and c.window or c.surface, m.radius)
    ui.draw_rect(r, focused and (opts.color or c.focus) or (hovered and c.border_strong or c.border), m.radius, "line",
      focused and 1.5 or 1)
    ui.push_clip(inner)
    lg.setFont(font)
    local ty = r.y + (r.h - font:getHeight()) / 2
    local caret_x = font:getWidth(e:before(e.cursor))
    if caret_x - s.scroll > inner.w - 4 then s.scroll = caret_x - inner.w + 4 end
    if caret_x - s.scroll < 0 then s.scroll = caret_x end
    if font:getWidth(e.text) < inner.w then s.scroll = 0 end
    if focused and e:has_selection() then
      local a, b = e:range()
      local x1 = inner.x - s.scroll + font:getWidth(e:before(a))
      local x2 = inner.x - s.scroll + font:getWidth(e:before(b))
      lg.setColor(c.selection)
      lg.rectangle("fill", x1, ty - 2, x2 - x1, font:getHeight() + 4)
    end
    if e.text == "" and opts.placeholder then
      lg.setColor(c.text_faint)
      lg.print(opts.placeholder, math.floor(inner.x), math.floor(ty))
    else
      lg.setColor(c.text)
      lg.print(e.text, math.floor(inner.x - s.scroll), math.floor(ty))
    end
    if focused then
      s.blink = s.blink + ui.dt
      if s.blink % 1.06 < 0.6 then
        lg.setColor(opts.color or c.focus)
        lg.rectangle("fill", math.floor(inner.x - s.scroll + caret_x), ty - 1, 2, font:getHeight() + 2)
      end
    end
    ui.pop_clip()
    if opts.tooltip then ui.tooltip(opts.tooltip, id) end
    return e.text, changed, submitted
  end

  -- ------------------------------------------------------- dropdown ---

  -- Pick one of `options` (a list of strings). Returns index, changed.
  function ui.dropdown(name, index, options, opts)
    opts = opts or {}
    local id = ui.id(name)
    local r = with_label(place(opts), opts)
    local hovered, _, clicked = ui.interact(id, r)
    local c, m = C(), M()
    ui.draw_rect(r, hovered and c.surface_hover or c.surface, m.radius)
    ui.draw_text(options[index] or "", rect.new(r.x, r.y, r.w - 28, r.h), theme.fonts.body, c.text, "left", m.pad)
    ui.icon("chevron_down", r.x + r.w - 16, r.y + r.h / 2, 14, c.text_muted)
    if hovered then ui.set_cursor("hand") end
    if clicked then
      local items = {}
      for i, o in ipairs(options) do
        items[i] = { label = o, checked = i == index, run = function() ui.state(id).picked = i end }
      end
      ui.open_menu(id .. "#menu", items, rect.new(r.x, r.y + r.h + 4, r.w, 0))
    end
    local s = ui.state(id, {})
    if s.picked then
      local p = s.picked
      s.picked = nil
      if p ~= index then return p, true end
    end
    if opts.tooltip then ui.tooltip(opts.tooltip, id) end
    return index, false
  end

  -- --------------------------------------------------------- slider ---

  -- A draggable number. opts: min, max, step, label, format.
  -- Returns value, changed.
  function ui.slider(name, value, opts)
    opts = opts or {}
    local id = ui.id(name)
    local r = with_label(place(opts), opts)
    local lo, hi = opts.min or 0, opts.max or 1
    local _, _, _, held = ui.interact(id, r)
    local c, m = C(), M()
    local changed = false
    if held then
      local t = math.max(0, math.min(1, (input.mx - r.x) / math.max(1, r.w)))
      local v = lo + (hi - lo) * t
      if opts.step then v = math.floor(v / opts.step + 0.5) * opts.step end
      if v ~= value then value, changed = v, true end
    end
    local t = (value - lo) / math.max(1e-9, hi - lo)
    local track = rect.new(r.x, r.y + r.h / 2 - 3, r.w, 6)
    ui.draw_rect(track, c.surface_active, 3)
    ui.draw_rect(rect.new(track.x, track.y, track.w * t, track.h), opts.color or c.accent, 3)
    lg.setColor(c.text)
    lg.circle("fill", r.x + r.w * t, r.y + r.h / 2, 7, 24)
    if ui.hot_prev == id or held then ui.set_cursor("hand") end
    local text = opts.format and opts.format(value) or tostring(value)
    ui.tooltip(text, id)
    return value, changed
  end
end
