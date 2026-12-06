-- Rectangles for laying things out: { x, y, w, h }.
--
-- The cut_* functions slice a strip off a rectangle and shrink it, which
-- makes layouts read top to bottom:
--   local header = rect.cut_top(panel, 40)   -- panel is now 40 shorter
local rect = {}

function rect.new(x, y, w, h)
  return { x = x, y = y, w = math.max(0, w), h = math.max(0, h) }
end

function rect.copy(r) return rect.new(r.x, r.y, r.w, r.h) end

function rect.contains(r, px, py)
  return px >= r.x and py >= r.y and px < r.x + r.w and py < r.y + r.h
end

function rect.intersect(a, b)
  local x1, y1 = math.max(a.x, b.x), math.max(a.y, b.y)
  local x2, y2 = math.min(a.x + a.w, b.x + b.w), math.min(a.y + a.h, b.y + b.h)
  return rect.new(x1, y1, x2 - x1, y2 - y1)
end

-- Shrinks by l (all sides) or l, t, r, b.
function rect.inset(r, l, t, rr, b)
  t, rr, b = t or l, rr or l, b or t or l
  return rect.new(r.x + l, r.y + t, r.w - l - rr, r.h - t - b)
end

function rect.cut_top(r, h)
  h = math.min(h, r.h)
  local out = rect.new(r.x, r.y, r.w, h)
  r.y, r.h = r.y + h, r.h - h
  return out
end

function rect.cut_bottom(r, h)
  h = math.min(h, r.h)
  local out = rect.new(r.x, r.y + r.h - h, r.w, h)
  r.h = r.h - h
  return out
end

function rect.cut_left(r, w)
  w = math.min(w, r.w)
  local out = rect.new(r.x, r.y, w, r.h)
  r.x, r.w = r.x + w, r.w - w
  return out
end

function rect.cut_right(r, w)
  w = math.min(w, r.w)
  local out = rect.new(r.x + r.w - w, r.y, w, r.h)
  r.w = r.w - w
  return out
end

-- A w×h rectangle centred in r.
function rect.center(r, w, h)
  return rect.new(math.floor(r.x + (r.w - w) / 2), math.floor(r.y + (r.h - h) / 2), w, h)
end

-- Splits r into columns. Each weight is a number (a share of the space
-- left over) or a string of pixels ("120"). gap goes between columns.
function rect.columns(r, weights, gap)
  gap = gap or 0
  local fixed, shares = 0, 0
  for _, wt in ipairs(weights) do
    if type(wt) == "string" then fixed = fixed + tonumber(wt) else shares = shares + wt end
  end
  local free = math.max(0, r.w - fixed - gap * (#weights - 1))
  local out, x = {}, r.x
  for i, wt in ipairs(weights) do
    local w = type(wt) == "string" and tonumber(wt) or (shares > 0 and free * wt / shares or 0)
    if i == #weights then w = r.x + r.w - x end
    out[i] = rect.new(math.floor(x + 0.5), r.y, math.floor(w + 0.5), r.h)
    x = x + w + gap
  end
  return out
end

-- The same, top to bottom.
function rect.rows(r, weights, gap)
  local flipped = rect.columns(rect.new(r.y, r.x, r.h, r.w), weights, gap)
  local out = {}
  for i, c in ipairs(flipped) do out[i] = rect.new(r.x, c.x, r.w, c.w) end
  return out
end

return rect
