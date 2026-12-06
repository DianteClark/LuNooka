local zip = require("util.zip")
local gif = require("util.gif")
local project = require("core.project")
local export = require("core.export")

return {
  crc32_matches_the_standard = function()
    equal(zip.crc32("The quick brown fox jumps over the lazy dog"), 0x414FA339)
    equal(zip.crc32(""), 0)
  end,

  zips_open_in_love = function()
    local z = zip.new()
    z:add("hello.txt", "hi there")
    z:add("folder/pic.bin", string.rep("\0\255", 100))
    local bytes = z:finish()
    local data = love.filesystem.newFileData(bytes, "test.zip")
    check(love.filesystem.mount(data, "test.zip", "ziptest"), "it mounts")
    equal(love.filesystem.read("ziptest/hello.txt"), "hi there")
    equal(#love.filesystem.read("ziptest/folder/pic.bin"), 200)
    love.filesystem.unmount(data)
  end,

  finds_the_zip_on_the_end_of_a_program = function()
    local z = zip.new()
    z:add("main.lua", "print(1)")
    local program = string.rep("x", 5000)
    equal(zip.start_of(program .. z:finish()), 5000)
    equal(zip.start_of("no zip here"), nil)
  end,

  gifs_are_well_formed = function()
    local frames = {}
    for i = 1, 3 do
      local f = love.image.newImageData(8, 6)
      f:mapPixel(function(x, y) return (x + i) % 2, y / 6, 0.5, 1 end)
      frames[i] = f
    end
    local job = gif.new(frames, { delay = 10, scale = 2 })
    local done
    for _ = 1, 1000 do
      done = job:step(0.01)
      if done then break end
    end
    check(done, "it finishes")
    local g = job.result
    equal(g:sub(1, 6), "GIF89a")
    equal(g:byte(7) + g:byte(8) * 256, 16, "twice as wide")
    equal(g:sub(-1), ";")
  end,

  games_pack_into_a_love_file = function()
    project.ROOT = "test-projects"
    local p = assert(project.create("Test Share"))
    local bytes = export.love_file(p)
    local data = love.filesystem.newFileData(bytes, "game.love")
    check(love.filesystem.mount(data, "game.love", "lovetest"))
    check(love.filesystem.read("lovetest/main.lua"):find("LuNooka"), "the player")
    check(love.filesystem.getInfo("lovetest/engine/world.lua"), "the engine")
    check(love.filesystem.getInfo("lovetest/core/tilemap.lua"))
    check(love.filesystem.read("lovetest/game/code/Game.lua"):find("function create"), "the game's code")
    check(love.filesystem.read("lovetest/conf.lua"):find("Test Share", 1, true), "its name")
    love.filesystem.unmount(data)
    project.delete(p.slug)
  end,

  cartridges_open_as_new_projects = function()
    project.ROOT = "test-projects"
    local p = assert(project.create("Test Remix"))
    assert(p:write_code("Game", "-- my version"))
    local bytes = export.cartridge(p)
    local slug = assert(export.import(bytes, "remix.lunooka"))
    check(slug ~= p.slug, "a new project, not the same one")
    local copy = assert(project.open(slug))
    equal(copy:read_code("Game"), "-- my version")
    equal(copy.data.remix_of[1], "Test Remix", "it remembers where it came from")
    local slug2 = assert(export.import(export.love_file(p), "game.love"))
    equal(project.open(slug2):read_code("Game"), "-- my version", "a play file opens for remixing too")
    project.delete(slug2)
    local none, err = export.import("not a zip at all", "x.zip")
    equal(none, nil)
    check(err, "a friendly reason")
    project.delete(p.slug)
    project.delete(slug)
  end,
}
