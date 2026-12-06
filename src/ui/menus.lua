-- Pop-up menus: drop-downs, the menu bar, and right-click menus.
--
-- items: { label, shortcut, run, enabled = true, checked } or
--        { separator = true }
local rect = require("ui.rect")

local lg = love.graphics

return function(ui)
  local theme = ui.theme
  local input = ui.input
  local open -- { id, items, x, y, w, fresh }

  -- Opens a menu under `anchor` (a rect; its bottom-left is the corner).
  function ui.open_menu(id, items, anchor)
    open = { id = id, items = items, x = anchor.x, y = anchor.y + (anchor.h or 0),
      w = anchor.w or 0, fresh = true }
  end

  -- Opens a menu where the mouse is.
  function ui.context_menu(items)
    ui.open_menu("context", items, rect.new(input.mx, input.my, 0, 0))
  end

  function ui.menu_open(id)
    return open ~= nil and (id == nil or open.id == id)
  end

  function ui.close_menu() open = nil end

  -- Call once per frame (the app does): draws the open menu, if any.
  function ui.menus_frame()
    if not open then return end
    local menu = open
    ui.overlay(function()
      local c, m = theme.colors, theme.m
      local f, fs = theme.fonts.body, theme.fonts.small
      local row = m.small_row + 4
      local w = menu.w
      local h = 8
      for _, it in ipairs(menu.items) do
        if it.separator then h = h + 9
        else
          h = h + row
          w = math.max(w, f:getWidth(it.label) + (it.shortcut and fs:getWidth(it.shortcut) + 36 or 0) + 56)
        end
      end
      local sw, sh = lg.getDimensions()
      local x = math.min(menu.x, sw - w - 6)
      local y = menu.y
      if y + h > sh - 6 then y = math.max(6, menu.y - h - (menu.y > input.my and 0 or 0)) end
      local box = rect.new(x, y, w, h)
      ui.block(box, "menu:block")
      ui.draw_shadow(box, m.radius)
      ui.draw_rect(box, c.surface, m.radius)
      ui.draw_rect(box, c.border, m.radius, "line")
      local yy = y + 4
      for i, it in ipairs(menu.items) do
        if it.separator then
          lg.setColor(c.border)
          lg.setLineWidth(1)
          lg.line(x + 10, yy + 4.5, x + w - 10, yy + 4.5)
          yy = yy + 9
        else
          local ir = rect.new(x + 4, yy, w - 8, row)
          local enabled = it.enabled ~= false
          local hovered, _, clicked = ui.interact("menu:item" .. i, ir)
          if hovered and enabled then
            ui.draw_rect(ir, c.surface_hover, m.radius - 3)
            ui.set_cursor("hand")
          end
          if it.checked then ui.icon("check", ir.x + 14, ir.y + row / 2, 14, c.accent) end
          ui.draw_text(it.label, rect.new(ir.x + 28, ir.y, ir.w - 32, row), f, enabled and c.text or c.text_faint, "left")
          if it.shortcut then
            ui.draw_text(it.shortcut, rect.new(ir.x, ir.y, ir.w - 10, row), fs, c.text_faint, "right")
          end
          if clicked and enabled then
            open = nil
            if it.run then it.run() end
          end
          yy = yy + row
        end
      end
      -- Clicking outside (not the click that opened it) or Esc closes it.
      if open == menu then
        if (input.pressed[1] or input.pressed[2]) and not menu.fresh and not rect.contains(box, input.mx, input.my) then
          open = nil
        end
        for _, k in ipairs(input.keys) do if k.key == "escape" then open = nil end end
        menu.fresh = false
      end
    end)
  end
end
