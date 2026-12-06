-- Short messages that pop up at the bottom and fade away: "Saved".
local rect = require("ui.rect")

local lg = love.graphics

local toast = { items = {} }

-- kind: "info" | "success" | "warning" | "danger"
function toast.show(text, kind)
  table.insert(toast.items, 1, { text = text, kind = kind or "info", t = 0 })
  while #toast.items > 3 do table.remove(toast.items) end
end

function toast.update(dt)
  for i = #toast.items, 1, -1 do
    local it = toast.items[i]
    it.t = it.t + dt
    if it.t > 3.2 then table.remove(toast.items, i) end
  end
end

-- Draws the messages stacked upwards from `bottom`, centred.
function toast.draw(ui, bottom)
  local theme = ui.theme
  local c, m = theme.colors, theme.m
  local f = theme.fonts.label
  local sw = lg.getWidth()
  local y = bottom
  local colors = { info = c.lavender, success = c.mint, warning = c.sunflower, danger = c.danger }
  for _, it in ipairs(toast.items) do
    local a = math.min(1, it.t * 6, (3.2 - it.t) * 3)
    local w = f:getWidth(it.text) + m.pad * 2 + 18
    local h = m.row + 4
    y = y - h - m.gap
    local r = rect.new(math.floor((sw - w) / 2), y + math.floor((1 - a) * 8), w, h)
    ui.draw_shadow(r, h / 2)
    ui.draw_rect(r, theme.alpha(c.surface_active, a), h / 2)
    lg.setColor(theme.alpha(colors[it.kind] or c.lavender, a))
    lg.circle("fill", r.x + m.pad + 2, r.y + h / 2, 4, 16)
    ui.draw_text(it.text, rect.new(r.x + m.pad + 12, r.y, w - m.pad - 12, h), f, theme.alpha(c.text, a), "left")
  end
end

return toast
