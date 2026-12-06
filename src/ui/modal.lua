-- Dialogs that sit in the middle of the window, over a dimmed backdrop.
--   open = ui.modal("rename", open, { title = "Rename", width = 420, height = 200 },
--     function(r, close) ... end)
-- Returns whether it's still open. Esc or the × closes it.
local rect = require("ui.rect")

local lg = love.graphics

return function(ui)
  local theme = ui.theme
  local input = ui.input

  function ui.modal(name, is_open, opts, body)
    local st = ui.state("modal:" .. name, {})
    if not is_open then st.closed = nil return false end
    if st.closed then
      -- Closed last frame (the dialog draws after everything else).
      st.closed = nil
      ui.forget("anim:modal:" .. name)
      return false
    end
    opts = opts or {}
    ui.modal_seen = true
    local function close() st.closed = true end
    ui.overlay(function()
      local c, m = theme.colors, theme.m
      local sw, sh = lg.getDimensions()
      local screen = rect.new(0, 0, sw, sh)
      local t = ui.anim("modal:" .. name, 1, 16)
      ui.block(screen, "modal:back:" .. name)
      lg.setColor(0, 0, 0, 0.45 * t)
      lg.rectangle("fill", 0, 0, sw, sh)
      local w = math.min(sw - 40, (opts.width or 440) * theme.zoom)
      local h = math.min(sh - 40, (opts.height or 240) * theme.zoom)
      local box = rect.center(screen, w, h)
      box.y = box.y + math.floor((1 - t) * 14)
      ui.block(box, "modal:box:" .. name)
      ui.draw_shadow(box, m.radius + 4)
      ui.draw_rect(box, c.panel, m.radius + 4)
      ui.draw_rect(box, c.border, m.radius + 4, "line")
      local inner = rect.inset(box, m.pad * 1.75)
      if opts.title then
        local head = rect.cut_top(inner, theme.fonts.heading:getHeight() + 8)
        ui.draw_text(opts.title, head, theme.fonts.heading, c.text, "left")
        rect.cut_top(inner, m.gap)
      end
      if opts.closable ~= false then
        local xr = rect.new(box.x + box.w - 40, box.y + 12, 28, 28)
        if ui.icon_button("close", { rect = xr, id = "modal:x:" .. name, icon_size = 13 }) then close() end
      end
      ui.push_id(name)
      body(inner, close)
      ui.pop_id()
      for _, k in ipairs(input.keys) do
        if k.key == "escape" and opts.closable ~= false then close() end
      end
    end)
    return true
  end
end
