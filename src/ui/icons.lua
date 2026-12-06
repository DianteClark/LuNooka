-- Small vector icons, drawn on a 16×16 grid and scaled to any size, so
-- they stay sharp at every interface size.
--   ui.icon("play", cx, cy, 16, color)
local lg = love.graphics

return function(ui)
  local draw = {}
  local ox, oy, k = 0, 0, 1

  local function X(v) return ox + (v - 8) * k end
  local function Y(v) return oy + (v - 8) * k end
  local function line(...)
    local pts = { ... }
    for i = 1, #pts, 2 do pts[i], pts[i + 1] = X(pts[i]), Y(pts[i + 1]) end
    lg.line(pts)
  end
  local function poly(mode, ...)
    local pts = { ... }
    for i = 1, #pts, 2 do pts[i], pts[i + 1] = X(pts[i]), Y(pts[i + 1]) end
    if mode == "fill" and not love.math.isConvex(pts) then
      -- LÖVE only fills convex shapes; split the others into triangles.
      local ok, tris = pcall(love.math.triangulate, pts)
      if ok then
        for _, tri in ipairs(tris) do lg.polygon("fill", tri) end
        return
      end
    end
    lg.polygon(mode, pts)
  end
  local function circle(mode, x, y, r) lg.circle(mode, X(x), Y(y), r * k, 24) end
  local function box(mode, x, y, w, h, r) lg.rectangle(mode, X(x), Y(y), w * k, h * k, (r or 0) * k, (r or 0) * k) end

  draw.play = function() poly("fill", 4.5, 2.5, 13.5, 8, 4.5, 13.5) end
  draw.pause = function() box("fill", 4, 3, 3, 10, 1) box("fill", 9, 3, 3, 10, 1) end
  draw.stop = function() box("fill", 3.5, 3.5, 9, 9, 1.5) end
  draw.restart = function() -- a circling arrow
    local pts = {}
    for i = 0, 20 do
      local t = math.rad(-60 + i * 13.5)
      pts[#pts + 1], pts[#pts + 2] = 8 + math.cos(t) * 5.5, 8 + math.sin(t) * 5.5
    end
    line(unpack(pts))
    poly("fill", 13.2, 1.8, 13.6, 6.6, 9, 5.4)
  end
  draw.step = function() poly("fill", 3, 2.5, 10.5, 8, 3, 13.5) box("fill", 11, 3, 2.5, 10, 1) end
  draw.volume = function()
    poly("fill", 2, 6, 5, 6, 9, 2.5, 9, 13.5, 5, 10, 2, 10)
    line(11.5, 5.5, 12.5, 8, 11.5, 10.5)
  end
  draw.mute = function()
    poly("fill", 2, 6, 5, 6, 9, 2.5, 9, 13.5, 5, 10, 2, 10)
    line(11, 6, 15, 10)
    line(15, 6, 11, 10)
  end
  draw.bug = function()
    box("line", 5, 5, 6, 8.5, 3)
    line(8, 5, 8, 13.5)
    line(5, 8, 2, 7)
    line(11, 8, 14, 7)
    line(5, 11, 2, 12.5)
    line(11, 11, 14, 12.5)
    line(6, 5, 5, 2.5)
    line(10, 5, 11, 2.5)
  end
  draw.eye = function()
    poly("line", 1.5, 8, 4, 4.5, 8, 3.5, 12, 4.5, 14.5, 8, 12, 11.5, 8, 12.5, 4, 11.5)
    circle("fill", 8, 8, 2.2)
  end
  draw.code = function()
    line(5.5, 4, 1.5, 8, 5.5, 12)
    line(10.5, 4, 14.5, 8, 10.5, 12)
    line(9.5, 2.5, 6.5, 13.5)
  end
  draw.art = function() -- a brush
    line(13.5, 2.5, 7, 9)
    poly("fill", 7.5, 8, 9, 9.5, 6, 13.5, 2, 14, 3, 11)
  end
  draw.map = function()
    poly("line", 1.5, 3.5, 5.5, 2, 10.5, 3.5, 14.5, 2, 14.5, 12.5, 10.5, 14, 5.5, 12.5, 1.5, 14)
    line(5.5, 2, 5.5, 12.5)
    line(10.5, 3.5, 10.5, 14)
  end
  draw.sound = function() -- a note
    line(6, 12, 6, 3, 13, 1.5, 13, 10.5)
    circle("fill", 4, 12, 2.2)
    circle("fill", 11, 10.5, 2.2)
  end
  draw.share = function()
    line(8, 10, 8, 1.5)
    line(4.5, 5, 8, 1.5, 11.5, 5)
    line(3, 8, 2.5, 14, 13.5, 14, 13, 8)
  end
  draw.home = function()
    line(2, 8, 8, 2.5, 14, 8)
    line(3.5, 6.5, 3.5, 14, 12.5, 14, 12.5, 6.5)
    box("line", 6.5, 9.5, 3, 4.5)
  end
  draw.plus = function() line(8, 2.5, 8, 13.5) line(2.5, 8, 13.5, 8) end
  draw.minus = function() line(2.5, 8, 13.5, 8) end
  draw.close = function() line(3.5, 3.5, 12.5, 12.5) line(12.5, 3.5, 3.5, 12.5) end
  draw.check = function() line(2.5, 8.5, 6.5, 12.5, 13.5, 3.5) end
  draw.chevron_down = function() line(4, 6, 8, 10, 12, 6) end
  draw.chevron_right = function() line(6, 4, 10, 8, 6, 12) end
  draw.chevron_left = function() line(10, 4, 6, 8, 10, 12) end
  draw.folder = function()
    poly("line", 1.5, 4, 6, 4, 7.5, 5.5, 14.5, 5.5, 14.5, 13, 1.5, 13)
  end
  draw.search = function()
    circle("line", 6.8, 6.8, 4.3)
    line(10, 10, 14, 14)
  end
  draw.gear = function()
    circle("line", 8, 8, 2.3)
    for i = 0, 7 do
      local a = i * math.pi / 4
      line(8 + math.cos(a) * 4.5, 8 + math.sin(a) * 4.5, 8 + math.cos(a) * 6.5, 8 + math.sin(a) * 6.5)
    end
    circle("line", 8, 8, 4.6)
  end
  draw.trash = function()
    line(2.5, 4, 13.5, 4)
    line(6, 4, 6.5, 2, 9.5, 2, 10, 4)
    poly("line", 3.8, 4, 4.8, 14, 11.2, 14, 12.2, 4)
  end
  draw.copy = function()
    box("line", 5, 5, 9, 9.5, 1.5)
    line(3, 11, 2, 11, 2, 2, 10.5, 2, 10.5, 3)
  end
  draw.pencil = function()
    poly("fill", 3, 13, 3.5, 10, 11, 2.5, 13.5, 5, 6, 12.5)
  end
  draw.eraser = function()
    poly("line", 2.5, 10.5, 8.5, 4.5, 13.5, 9.5, 9.5, 13.5, 5.5, 13.5)
    line(5.5, 7.5, 10.5, 12.5)
    line(9.5, 13.5, 14, 13.5)
  end
  draw.bucket = function()
    poly("line", 2.5, 7.5, 7.5, 2.5, 12.5, 7.5, 7.5, 12.5)
    line(2.5, 7.5, 12.5, 7.5)
    circle("fill", 13.5, 11.5, 1.6)
  end
  draw.line_tool = function() line(3, 13, 13, 3) circle("fill", 3, 13, 1.6) circle("fill", 13, 3, 1.6) end
  draw.rect_tool = function() box("line", 2.5, 3.5, 11, 9, 1) end
  draw.ellipse_tool = function()
    local pts = {}
    for i = 0, 24 do
      local t = i / 24 * math.pi * 2
      pts[#pts + 1], pts[#pts + 2] = 8 + math.cos(t) * 5.8, 8 + math.sin(t) * 4.3
    end
    line(unpack(pts))
  end
  draw.picker = function()
    line(3, 13, 9, 7)
    poly("fill", 8, 5, 11, 2, 14, 5, 11, 8)
  end
  draw.move = function()
    line(8, 1.5, 8, 14.5)
    line(1.5, 8, 14.5, 8)
    line(6, 3.5, 8, 1.5, 10, 3.5)
    line(6, 12.5, 8, 14.5, 10, 12.5)
    line(3.5, 6, 1.5, 8, 3.5, 10)
    line(12.5, 6, 14.5, 8, 12.5, 10)
  end
  draw.hitbox = function()
    for i = 0, 3 do
      line(2.5 + i * 3, 2.5, 3.8 + i * 3, 2.5)
      line(2.5 + i * 3, 13.5, 3.8 + i * 3, 13.5)
      line(2.5, 2.5 + i * 3, 2.5, 3.8 + i * 3)
      line(13.5, 2.5 + i * 3, 13.5, 3.8 + i * 3)
    end
    circle("fill", 8, 8, 1.8)
  end
  draw.mirror = function()
    line(8, 1.5, 8, 14.5)
    poly("fill", 6, 4, 6, 12, 1.5, 12)
    poly("line", 10, 4, 10, 12, 14.5, 12)
  end
  draw.grid = function()
    box("line", 2.5, 2.5, 11, 11, 1)
    line(6.2, 2.5, 6.2, 13.5)
    line(9.8, 2.5, 9.8, 13.5)
    line(2.5, 6.2, 13.5, 6.2)
    line(2.5, 9.8, 13.5, 9.8)
  end
  draw.onion = function()
    box("line", 1.5, 4.5, 8, 8, 1.5)
    box("fill", 6.5, 3.5, 8, 8, 1.5)
  end
  draw.swap = function()
    line(4, 5, 12, 5)
    line(10, 3, 12, 5, 10, 7)
    line(12, 11, 4, 11)
    line(6, 9, 4, 11, 6, 13)
  end
  draw.edit = function() -- a pencil
    poly("line", 3, 13, 3.5, 10, 11, 2.5, 13.5, 5, 6, 12.5)
    line(9.5, 4, 12, 6.5)
  end
  draw.undo = function()
    line(5, 3, 2, 6, 5, 9)
    line(2, 6, 10, 6)
    lg.arc("line", "open", X(10), Y(9.5), 3.5 * k, -math.pi / 2, math.pi / 2, 12)
    line(10, 13, 6, 13)
  end
  draw.redo = function()
    line(11, 3, 14, 6, 11, 9)
    line(14, 6, 6, 6)
    lg.arc("line", "open", X(6), Y(9.5), 3.5 * k, math.pi / 2, math.pi * 1.5, 12)
    line(6, 13, 10, 13)
  end
  draw.save = function()
    poly("line", 2, 2, 11.5, 2, 14, 4.5, 14, 14, 2, 14)
    box("line", 4.5, 2, 6, 3.5)
    box("line", 4, 9, 8, 5)
  end
  draw.dots = function()
    circle("fill", 3.5, 8, 1.3) circle("fill", 8, 8, 1.3) circle("fill", 12.5, 8, 1.3)
  end
  draw.moon = function()
    lg.arc("line", "open", X(8), Y(8), 6 * k, math.pi * 0.35, math.pi * 1.65, 24)
    lg.arc("line", "open", X(11), Y(6.5), 4.6 * k, math.pi * 0.62, math.pi * 1.38, 24)
  end
  draw.sun = function()
    circle("line", 8, 8, 3)
    for i = 0, 7 do
      local a = i * math.pi / 4
      line(8 + math.cos(a) * 5, 8 + math.sin(a) * 5, 8 + math.cos(a) * 6.8, 8 + math.sin(a) * 6.8)
    end
  end
  draw.external = function()
    line(9, 2, 14, 2, 14, 7)
    line(14, 2, 7.5, 8.5)
    line(11.5, 9.5, 11.5, 14, 2, 14, 2, 4.5, 6.5, 4.5)
  end
  draw.keyboard = function()
    box("line", 1.5, 4, 13, 8.5, 1.5)
    for _, x in ipairs({ 4, 6.5, 9, 11.5 }) do box("fill", x - 0.6, 6.2, 1.2, 1.2) end
    line(5, 10, 11, 10)
  end
  draw.book = function()
    poly("line", 8, 4, 3, 2.5, 3, 12.5, 8, 14, 13, 12.5, 13, 2.5)
    line(8, 4, 8, 14)
  end
  draw.heart = function()
    poly("fill", 8, 14, 2.2, 8, 2, 5, 4, 2.8, 6.5, 3, 8, 5, 9.5, 3, 12, 2.8, 14, 5, 13.8, 8)
  end
  draw.star = function()
    local pts = {}
    for i = 0, 9 do
      local a = -math.pi / 2 + i * math.pi / 5
      local rr = i % 2 == 0 and 6.5 or 2.8
      pts[#pts + 1] = 8 + math.cos(a) * rr
      pts[#pts + 1] = 8.5 + math.sin(a) * rr
    end
    poly("fill", unpack(pts))
  end
  draw.sparkle = function()
    poly("fill", 8, 1.5, 9.5, 6.5, 14.5, 8, 9.5, 9.5, 8, 14.5, 6.5, 9.5, 1.5, 8, 6.5, 6.5)
  end

  ui.icons = draw

  -- Draws icon `name` centred at cx, cy, size pixels across.
  function ui.icon(name, cx, cy, size, color)
    local fn = draw[name]
    if not fn then return end
    ox, oy, k = cx, cy, size / 16
    lg.setColor(color or ui.theme.colors.text)
    lg.setLineWidth(math.max(1.25, 1.6 * k))
    lg.setLineJoin("bevel")
    fn()
  end
end
