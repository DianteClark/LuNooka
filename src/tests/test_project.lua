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
