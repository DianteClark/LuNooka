local project = require("core.project")
-- Tests keep their projects out of the real "projects" folder.
project.ROOT = "test-projects"

local made = {}
local function make(name)
  local p = assert(project.create(name))
  made[#made + 1] = p.slug
  return p
end

local function cleanup()
  for _, slug in ipairs(made) do project.delete(slug) end
  made = {}
end

return {
  create_open_save = function()
    local p = make("Test Fruit Drop")
    equal(p.slug, project.slugify("Test Fruit Drop"))
    p:rename("Test Fruit Drop 2")
    check(p:is_dirty())
    assert(p:save())
    check(not p:is_dirty())
    local again = assert(project.open(p.slug))
    equal(again.data.name, "Test Fruit Drop 2")
    cleanup()
  end,

  slugs_never_clash = function()
    local a = make("Test Same")
    local b = make("Test Same")
    check(a.slug ~= b.slug)
    cleanup()
  end,

  list_and_duplicate_and_delete = function()
    local p = make("Test Listy")
    local copy = assert(project.duplicate(p.slug))
    made[#made + 1] = copy
    local names = {}
    for _, e in ipairs(project.list()) do names[e.slug] = e.name end
    equal(names[p.slug], "Test Listy")
    equal(names[copy], "Test Listy copy")
    cleanup()
    equal(love.filesystem.getInfo(project.path(p.slug)), nil, "deleted")
  end,

  new_games_start_with_code = function()
    local p = make("Test Code")
    equal(p.data.game.width, 320, "a new game has a size straight away")
    local src = p:sources()
    equal(src[1].name, "Game")
    check(#src >= 2)
    check(src[1].text:find("function create"), "the starter game is there")
    local stamp = p:code_stamp()
    assert(p:write_code("Extra", "-- hi there"))
    check(p:code_stamp() ~= stamp, "the stamp notices changes")
    equal(p:object_names()[#p:object_names()], "Extra")
    cleanup()
  end,

  objects_can_be_added_renamed_and_deleted = function()
    local p = make("Test Objects")
    assert(p:add_object("Coin", "w = 8"))
    local ok, err = p:add_object("Coin", "")
    equal(ok, nil, "no two objects with one name")
    check(err:find("already"), err)
    equal(p:add_object("my coin", ""), nil, "names have no spaces")
    assert(p:rename_object("Coin", "Gem"))
    equal(p:read_code("Gem"), "w = 8")
    equal(p:has_object("Coin"), false)
    equal(p:rename_object("Game", "Main"), nil, "the Game keeps its name")
    assert(p:delete_object("Gem"))
    equal(p:has_object("Gem"), false)
    cleanup()
  end,

  every_template_runs = function()
    local templates = require("core.templates")
    local world = require("engine.world")
    for _, kind in ipairs(templates.order) do
      local w = world.new({ sources = {
        { name = "Game", text = 'function create() spawn("Thing", 50, 50) spawn("Player", 10, 10) end' },
        { name = "Thing", text = templates.make(kind, "Thing") },
        { name = "Player", text = "" },
      } })
      w.muted = true
      for _ = 1, 30 do w:step() end
      check(not w.error, kind .. ": " .. (w.error and w.error.raw or ""))
    end
  end,

  jams_count_down = function()
    local jam = require("core.jam")
    local j = jam.new("Bubbles", 3600, 1000)
    equal(jam.left(j, 1000 + 1800), 1800)
    equal(jam.left(j, 99999), 0)
    equal(jam.clock(5400), "1:30:00")
    equal(jam.clock(90), "1:30")
    check(jam.pick(function() return 0 end, jam.THEMES[1]) ~= jam.THEMES[1], "a different theme")
  end,

  newer_files_are_refused = function()
    local p = make("Test Future")
    p.data.format = 999
    p:save()
    local again, err = project.open(p.slug)
    equal(again, nil)
    check(err:find("newer"), err)
    cleanup()
  end,
}
