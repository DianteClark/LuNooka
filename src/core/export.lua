-- Packing games up to share them, and opening games others shared.
--
--   export.love_file(p)   a .love file: the game and a small player for it
--   export.cartridge(p)   a .lunooka file: the whole project, to remix
--   export.windows(p)     a .zip with a Windows .exe (only on Windows)
--   export.import(bytes)  opens a shared .lunooka (or .zip) as a new project
local zip = require("util.zip")
local serialize = require("util.serialize")
local files = require("util.files")
local project = require("core.project")
local info = require("version")

local fs = love.filesystem
local export = { DIR = "exports" }

-- Every file under a folder (in the app or the save folder), as paths.
local function walk(dir, out, prefix)
  out = out or {}
  for _, f in ipairs(fs.getDirectoryItems(dir)) do
    local path = dir .. "/" .. f
    local kind = fs.getInfo(path)
    if kind and kind.type == "directory" then
      walk(path, out, (prefix or "") .. f .. "/")
    elseif kind and not f:match("%.bak$") and not f:match("%.tmp$") then
      out[#out + 1] = { path = path, name = (prefix or "") .. f }
    end
  end
  return out
end
export.walk = walk

-- The parts of LuNooka a game needs to run.
local RUNTIME = { "engine", "core/tilemap.lua", "util/serialize.lua" }

function export.love_file(p)
  local z = zip.new()
  z:add("main.lua", fs.read("player/main.lua"))
  z:add("conf.lua", string.format([[
-- Made with LuNooka %s.
function love.conf(t)
  t.identity = %q
  t.version = "11.5"
  t.window.title = %q
  t.window.width = %d
  t.window.height = %d
  t.modules.physics = false
  t.modules.video = false
end
]], info.version, "lunooka-" .. p.slug, p.data.name, p.data.game.width, p.data.game.height))
  for _, item in ipairs(RUNTIME) do
    local kind = fs.getInfo(item)
    if kind and kind.type == "directory" then
      for _, f in ipairs(walk(item)) do
        if f.name:match("%.lua$") and not f.name:match("^docs") then z:add(item .. "/" .. f.name, fs.read(f.path)) end
      end
    else
      z:add(item, fs.read(item))
    end
  end
  z:add("assets/fonts/Silkscreen-Regular.ttf", fs.read("assets/fonts/Silkscreen-Regular.ttf"))
  z:add("assets/fonts/Silkscreen-OFL.txt", fs.read("assets/fonts/Silkscreen-OFL.txt"))
  local meta = {
    name = p.data.name, width = p.data.game.width, height = p.data.game.height,
    start_map = p:start_map(), objects = p:object_names(), made_with = "LuNooka " .. info.version,
  }
  z:add("game/game.lua", serialize.encode(meta))
  local base = project.path(p.slug)
  for _, folder in ipairs({ project.CODE, project.ART, project.MAPS, project.SOUNDS }) do
    for _, f in ipairs(walk(base .. "/" .. folder)) do z:add("game/" .. folder .. "/" .. f.name, fs.read(f.path)) end
  end
  z:add("credits.txt", table.concat({
    p.data.name .. ", made with LuNooka (MIT licence): https://github.com/" .. info.repo,
    "Runs on LÖVE (zlib licence): https://love2d.org",
    "Pixel font: Silkscreen, by Jason Kottke (SIL Open Font Licence)",
  }, "\n") .. "\n")
  return z:finish()
end

-- The whole project, for someone else to open in LuNooka and remix.
function export.cartridge(p)
  local z = zip.new()
  for _, f in ipairs(walk(project.path(p.slug))) do z:add(f.name, fs.read(f.path)) end
  return z:finish()
end

-- Opens a shared cartridge as a new project. Returns the new slug, or nil
-- and a message.
function export.import(bytes, filename)
  local data = fs.newFileData(bytes, filename or "shared.zip")
  local mount = "import-" .. tostring(os.time()) .. tostring(math.random(1000, 9999))
  if not fs.mount(data, filename or "shared.zip", mount) then
    return nil, "that file isn't a LuNooka game (it couldn't be opened)"
  end
  -- The project can be at the top, or inside one folder.
  local root = mount
  if not fs.getInfo(root .. "/project.lua") then
    for _, f in ipairs(fs.getDirectoryItems(root)) do
      if fs.getInfo(root .. "/" .. f .. "/project.lua") then root = root .. "/" .. f break end
    end
  end
  local meta = serialize.decode(fs.read(root .. "/project.lua") or "")
  local from_play_file = false
  if type(meta) ~= "table" and fs.getInfo(root .. "/game/game.lua") then
    -- A play file (.love) made by LuNooka: its game folder is the project.
    local g = serialize.decode(fs.read(root .. "/game/game.lua") or "") or {}
    meta = { name = g.name, game = { width = g.width, height = g.height }, objects = g.objects, start_map = g.start_map }
    root = root .. "/game"
    from_play_file = true
  end
  if type(meta) ~= "table" then
    fs.unmount(data)
    return nil, "that file isn't a LuNooka game (it has no project.lua)"
  end
  local name = type(meta.name) == "string" and meta.name or "Shared game"
  local base = project.slugify(name)
  local slug, n = base, 2
  while fs.getInfo(project.path(slug)) do slug = base .. "-" .. n n = n + 1 end
  if from_play_file then files.write(project.path(slug, "project.lua"), serialize.encode(meta)) end
  for _, f in ipairs(walk(root)) do
    local ok = f.name == "game.lua" and from_play_file or files.write(project.path(slug, f.name), fs.read(f.path))
    if not ok then
      fs.unmount(data)
      return nil, "couldn't copy " .. f.name
    end
  end
  fs.unmount(data)
  -- Remember where it came from: remixes keep the story.
  local p = project.open(slug)
  if not p then return nil, "it was copied, but didn't open" end
  p.data.remix_of = p.data.remix_of or {}
  table.insert(p.data.remix_of, name)
  p.data.created = os.time()
  p:save()
  return slug
end

-- --------------------------------------------------------------- Windows ---

local WINDOWS_FILES = { "SDL2.dll", "OpenAL32.dll", "love.dll", "lua51.dll", "mpg123.dll", "msvcp120.dll",
  "msvcr120.dll", "license.txt" }

-- Can this computer make a Windows game? (LuNooka itself has to be the
-- Windows app, so its player can be borrowed.)
function export.can_make_windows()
  return love.system.getOS() == "Windows" and fs.isFused() and io ~= nil
end

function export.windows(p, love_bytes)
  if not export.can_make_windows() then return nil, "open LuNooka on Windows to make a Windows game" end
  local exe_path = fs.getSource()
  local fh = io.open(exe_path, "rb")
  if not fh then return nil, "couldn't read LuNooka's own program" end
  local exe = fh:read("*a")
  fh:close()
  local start = zip.start_of(exe)
  if not start then return nil, "couldn't find the player inside LuNooka" end
  local name = p.data.name:gsub("[^%w%-_ ]", ""):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then name = "Game" end
  local z = zip.new()
  z:add(name .. "/" .. name .. ".exe", exe:sub(1, start) .. love_bytes)
  local dir = fs.getSourceBaseDirectory()
  for _, f in ipairs(WINDOWS_FILES) do
    local h = io.open(dir .. "/" .. f, "rb")
    if h then
      z:add(name .. "/" .. f, h:read("*a"))
      h:close()
    end
  end
  return z:finish()
end

-- ------------------------------------------------------------------ files ---

function export.folder(p) return export.DIR .. "/" .. p.slug end

-- Saves bytes in the project's exports folder. Returns the path, or nil and a message.
function export.save(p, filename, bytes)
  local path = export.folder(p) .. "/" .. filename
  local ok, err = files.write(path, bytes)
  if not ok then return nil, err end
  fs.remove(path .. ".bak")
  return path
end

function export.list(p)
  local out = {}
  local dir = export.folder(p)
  for _, f in ipairs(fs.getDirectoryItems(dir)) do
    if not f:match("%.bak$") and not f:match("%.tmp$") then
      local i = fs.getInfo(dir .. "/" .. f)
      if i and i.type == "file" then out[#out + 1] = { name = f, size = i.size, modtime = i.modtime or 0 } end
    end
  end
  table.sort(out, function(a, b) return a.modtime > b.modtime end)
  return out
end

-- A file-friendly version of the game's name.
function export.file_name(p, ext)
  local n = p.data.name:gsub("[^%w%-_ ]", ""):gsub("%s+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
  if n == "" then n = p.slug end
  return n .. "." .. ext
end

return export
