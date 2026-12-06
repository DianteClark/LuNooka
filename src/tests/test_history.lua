local History = require("core.history")

return {
  undo_and_redo = function()
    local h = History.new()
    local t = { speed = 1 }
    h:set(t, "speed", 2, "Faster")
    h:set(t, "speed", 3, "Faster", nil)
    equal(t.speed, 3)
    equal(h:undo(), "Faster")
    equal(t.speed, 2)
    h:redo()
    equal(t.speed, 3)
  end,

  quick_changes_merge = function()
    local h = History.new()
    local t = { name = "" }
    for _, s in ipairs({ "F", "Fr", "Fru" }) do h:set(t, "name", s, "Type", "typing") end
    h:undo()
    equal(t.name, "", "one undo takes back all the typing")
  end,

  dirty_tracks_saves = function()
    local h = History.new()
    local t = {}
    check(not h:is_dirty())
    h:set(t, "x", 1)
    check(h:is_dirty())
    h:mark_saved()
    check(not h:is_dirty())
    h:undo()
    check(h:is_dirty(), "undoing after a save is a change too")
  end,
}
