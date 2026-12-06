-- Scrolling areas: content taller than its space scrolls with the wheel
-- (smoothly) or by dragging the scrollbar.
--   ui.begin_scroll("projects", r)
--   ... widgets using ui.next / ui.row ...
--   ui.end_scroll()
local rect = require("ui.rect")

local lg = love.graphics

return function(ui)
  local theme = ui.theme
  local input = ui.input
  local stack = {}

  function ui.begin_scroll(name, r, opts)
    opts = opts or {}
    local id = ui.id("scroll:" .. name)
    local s = ui.state(id, { y = 0, target = 0, content = 0 })
    local m = theme.m
    local inner = rect.new(r.x, r.y, r.w - (s.content > r.h and m.scrollbar + 4 or 0), r.h)
    stack[#stack + 1] = { id = id, r = rect.copy(r), s = s, pad = opts.pad or 0 }
    ui.push_clip(r)
    ui.begin_layout(rect.new(inner.x + (opts.pad or 0), inner.y + (opts.pad or 0) - math.floor(s.y),
      inner.w - (opts.pad or 0) * 2, 1e6), { gap = opts.gap })
    return inner
  end

  function ui.end_scroll()
    local top = table.remove(stack)
    local used = ui.end_layout()
    ui.pop_clip()
    local s, r, m = top.s, top.r, theme.m
    s.content = used + top.pad * 2
    local max = math.max(0, s.content - r.h)
    -- The wheel scrolls whichever area is under the mouse (the innermost).
    if ui.hoverable(r) and input.wheel_y ~= 0 and max > 0 then
      s.target = s.target - input.wheel_y * 48 * theme.zoom
      input.wheel_y = 0
    end
    s.target = math.max(0, math.min(max, s.target))
    s.y = s.y + (s.target - s.y) * math.min(1, ui.dt * 18)
    if math.abs(s.target - s.y) < 0.5 then s.y = s.target end
    -- Scrollbar
    if max > 0 then
      local track = rect.new(r.x + r.w - m.scrollbar - 2, r.y + 2, m.scrollbar, r.h - 4)
      local th = math.max(28, track.h * r.h / s.content)
      local ty = track.y + (track.h - th) * (s.y / max)
      local thumb = rect.new(track.x, ty, track.w, th)
      local hovered, pressed, _, held = ui.interact(top.id .. "#bar", track)
      if pressed then s.drag_from, s.drag_y = input.my, s.y end
      if held and s.drag_from then
        local per_pixel = max / math.max(1, track.h - th)
        s.target = math.max(0, math.min(max, s.drag_y + (input.my - s.drag_from) * per_pixel))
        s.y = s.target
      end
      local c = theme.colors
      ui.draw_rect(thumb, theme.alpha(c.text, (hovered or held) and 0.35 or 0.18), m.scrollbar / 2)
    end
  end

  -- Scrolls an area so that y (relative to its content) is visible.
  function ui.scroll_to(name, y)
    local s = ui.state(ui.id("scroll:" .. name), { y = 0, target = 0, content = 0 })
    s.target = y
  end
end
