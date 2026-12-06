-- A friendly placeholder for pages that are on their way: what the page
-- will be for, in a few words.
local ui = require("ui")
local rect = require("ui.rect")

local theme = ui.theme

return function(def)
  local page = { id = def.id, title = def.title, icon = def.icon, color = def.color }

  function page.draw(r)
    local c, m = theme.colors, theme.m
    local col = theme.page_color(def.id)
    local w = math.min(560 * theme.zoom, r.w - m.pad * 4)
    local box = rect.center(r, w, (200 + #def.points * 30) * theme.zoom)
    ui.draw_rect(rect.new(box.x + w / 2 - 36 * theme.zoom, box.y, 72 * theme.zoom, 72 * theme.zoom),
      theme.alpha(col, 0.16), 20 * theme.zoom)
    ui.icon(def.icon, box.x + w / 2, box.y + 36 * theme.zoom, 34 * theme.zoom, col)
    ui.begin_layout(rect.new(box.x, box.y + 92 * theme.zoom, w, box.h))
    ui.label(def.title, { font = theme.fonts.title, align = "center" })
    ui.paragraph(def.blurb, { align = "center" })
    ui.space(m.pad)
    for _, point in ipairs(def.points) do
      local row = ui.next(26 * theme.zoom)
      local f = theme.fonts.body
      local tw = math.min(f:getWidth(point) + 22, w)
      local x = row.x + (row.w - tw) / 2
      love.graphics.setColor(col)
      love.graphics.circle("fill", x + 5, row.y + row.h / 2, 3.5, 16)
      ui.draw_text(point, rect.new(x + 18, row.y, tw - 18, row.h), f, c.text_muted, "left")
    end
    ui.end_layout()
  end

  return page
end
