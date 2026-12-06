local rect = require("ui.rect")

return {
  cut_shrinks_the_rect = function()
    local r = rect.new(0, 0, 100, 50)
    local top = rect.cut_top(r, 10)
    equal(top.h, 10)
    equal(r.y, 10)
    equal(r.h, 40)
    local right = rect.cut_right(r, 30)
    equal(right.x, 70)
    equal(r.w, 70)
  end,

  columns_mix_fixed_and_shares = function()
    local cols = rect.columns(rect.new(0, 0, 220, 10), { 1, "100", 1 }, 10)
    equal(#cols, 3)
    equal(cols[2].w, 100)
    equal(cols[1].w, 50)
    equal(cols[3].x + cols[3].w, 220, "the last column reaches the edge")
  end,

  contains_and_intersect = function()
    local a = rect.new(0, 0, 10, 10)
    check(rect.contains(a, 5, 5))
    check(not rect.contains(a, 10, 5), "right edge is outside")
    local i = rect.intersect(a, rect.new(5, 5, 10, 10))
    equal(i.w, 5)
    equal(i.h, 5)
  end,
}
