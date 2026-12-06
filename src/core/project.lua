-- Projects: one folder each, inside "projects/" in LÖVE's save folder.
--
--   projects/<slug>/project.lua    name, dates, format, game size, object order
--   projects/<slug>/code/<Name>.lua one file per object ("Game" starts first)
--   projects/<slug>/art/<Name>.png  a sprite's frames, side by side
--   projects/<slug>/art/<Name>.lua  its hitbox, animations and tile kinds
--   projects/<slug>/maps/<Name>.lua tiles and placed objects
--   projects/<slug>/sounds/<Name>.lua a sound effect or a song
--
-- The slug (folder name) never changes after creation, so renaming a
-- project is just changing its name.
local serialize = require("util.serialize")
local files = require("util.files")
local History = require("core.history")
local starter = require("core.starter")
local Sprite = require("core.sprite")
local Map = require("core.tilemap")
local synth = require("engine.synth")
local info = require("version")

local fs = love.filesystem

local project = {
  ROOT = "projects",
  FORMAT = 1,
  CODE = "code",
  ART = "art",
  MAPS = "maps",
  SOUNDS = "sounds",
}

local Project = {}
Project.__index = Project

function project.path(slug, file)
  return project.ROOT .. "/" .. slug .. (file and ("/" .. file) or "")
end

-- A folder-friendly name: "Fruit Drop!" → "fruit-drop".
function project.slugify(name)
  local s = tostring(name or ""):lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
  if s == "" then s = "game" end
  return s:sub(1, 40)
end

local function unique_slug(base)
  local slug, n = base, 2
  while fs.getInfo(project.path(slug)) do
    slug = base .. "-" .. n
    n = n + 1
  end
  return slug
end

-- Fills in anything missing and refuses files from a newer LuNooka.
local function validate(data, slug)
  if type(data) ~= "table" then return nil, "the project file is unreadable" end
  if (tonumber(data.format) or 0) > project.FORMAT then
    return nil, "it was made with a newer LuNooka. Please update"
  end
  data.format = project.FORMAT
  data.name = type(data.name) == "string" and data.name ~= "" and data.name or slug
  data.created = tonumber(data.created) or os.time()
  data.modified = tonumber(data.modified) or data.created
  local g = type(data.game) == "table" and data.game or {}
  g.width = math.max(32, math.min(1920, math.floor(tonumber(g.width) or 320)))
  g.height = math.max(32, math.min(1080, math.floor(tonumber(g.height) or 180)))
  data.game = g
  if type(data.objects) ~= "table" then data.objects = {} end
  return data
end

local function wrap(slug, data)
  return setmetatable({ slug = slug, data = data, history = History.new() }, Project)
end

-- Makes a new project. Returns it, or nil and a message.
function project.create(name)
  name = tostring(name or ""):match("^%s*(.-)%s*$")
  if name == "" then name = "My game" end
  local slug = unique_slug(project.slugify(name))
  local now = os.time()
  local p = wrap(slug, validate({ format = project.FORMAT, name = name, created = now, modified = now }, slug))
  local ok, err = p:save()
  if not ok then return nil, err end
  ok, err = p:add_starter()
  if not ok then return nil, err end
  return p
end

-- Opens a project by slug. Falls back to the backup if the file is damaged.
function project.open(slug)
  local file = project.path(slug, "project.lua")
  local data, err = serialize.decode(files.read(file) or "")
  if not data and fs.getInfo(file .. ".bak") then
    data, err = serialize.decode(files.read(file .. ".bak") or "")
  end
  if not data then return nil, "couldn't read it (" .. tostring(err) .. ")" end
  data, err = validate(data, slug)
  if not data then return nil, err end
  local p = wrap(slug, data)
  -- Projects from before games had code get the starter game.
  if not fs.getInfo(project.path(slug, project.CODE), "directory") then p:add_starter() end
  return p
end

-- Every project, most recently changed first: { slug, name, modified }.
function project.list()
  local out = {}
  if not fs.getInfo(project.ROOT, "directory") then return out end
  for _, slug in ipairs(fs.getDirectoryItems(project.ROOT)) do
    local file = project.path(slug, "project.lua")
    if fs.getInfo(file, "file") then
      local data = validate(serialize.decode(files.read(file) or ""), slug)
      if data then
        out[#out + 1] = { slug = slug, name = data.name, modified = data.modified, created = data.created }
      else
        out[#out + 1] = { slug = slug, name = slug, modified = 0, broken = true }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.modified ~= b.modified then return a.modified > b.modified end
    return a.name < b.name
  end)
  return out
end

-- Copies a project under a new name. Returns the new slug.
function project.duplicate(slug, new_name)
  local src, err = project.open(slug)
  if not src then return nil, err end
  new_name = new_name or (src.data.name .. " copy")
  local new_slug = unique_slug(project.slugify(new_name))
  if not files.copy_tree(project.path(slug), project.path(new_slug)) then
    return nil, "couldn't copy the files"
  end
  local copy = project.open(new_slug)
  if not copy then return nil, "the copy didn't open" end
  copy.data.name = new_name
  copy.data.created = os.time()
  local ok, save_err = copy:save()
  if not ok then return nil, save_err end
  return new_slug
end

function project.delete(slug)
  if not slug or slug == "" or slug:find("%.%.") then return false end
  return files.remove_tree(project.path(slug))
end

function Project:save()
  self.data.modified = os.time()
  self.data.app_version = info.version
  local ok, err = files.write(project.path(self.slug, "project.lua"), serialize.encode(self.data))
  if ok then self.history:mark_saved() end
  return ok, err
end

function Project:rename(name)
  name = tostring(name or ""):match("^%s*(.-)%s*$")
  if name == "" or name == self.data.name then return end
  self.history:set(self.data, "name", name, "Rename project", "rename")
end

function Project:is_dirty() return self.history:is_dirty() end

-- ------------------------------------------------------------------ code ---

function project.valid_name(name)
  return type(name) == "string" and name:match("^[%a_][%w_]*$") ~= nil and #name <= 40
end

function Project:code_path(name)
  return project.path(self.slug, project.CODE .. "/" .. name .. ".lua")
end

function Project:add_starter()
  for _, name in ipairs(starter.order) do
    local ok, err = self:write_code(name, starter.files[name])
    if not ok then return nil, err end
  end
  self.data.objects = { unpack(starter.order) }
  return self:save()
end

function Project:write_code(name, text)
  if not project.valid_name(name) then return nil, "names can only have letters, numbers and _" end
  return files.write(self:code_path(name), text)
end

function Project:read_code(name)
  return files.read(self:code_path(name))
end

-- The names of all objects with code: the saved order first, then any others.
function Project:object_names()
  local dir = project.path(self.slug, project.CODE)
  local on_disk = {}
  for _, f in ipairs(fs.getDirectoryItems(dir)) do
    local name = f:match("^(.+)%.lua$")
    if name and project.valid_name(name) then on_disk[name] = true end
  end
  local out, seen = {}, {}
  for _, name in ipairs(self.data.objects) do
    if on_disk[name] and not seen[name] then out[#out + 1] = name seen[name] = true end
  end
  local rest = {}
  for name in pairs(on_disk) do if not seen[name] then rest[#rest + 1] = name end end
  table.sort(rest)
  for _, name in ipairs(rest) do out[#out + 1] = name end
  return out
end

function Project:has_object(name)
  return fs.getInfo(self:code_path(name), "file") ~= nil
end

-- Makes a new object with this code. Returns true, or nil and a message.
function Project:add_object(name, text)
  if not project.valid_name(name) then
    return nil, "a name needs letters (and maybe numbers or _), with no spaces"
  end
  if self:has_object(name) then return nil, "there's already an object called " .. name end
  local ok, err = self:write_code(name, text)
  if not ok then return nil, err end
  local list = self.data.objects
  local seen = false
  for _, n in ipairs(list) do if n == name then seen = true end end
  if not seen then list[#list + 1] = name end
  return self:save()
end

function Project:rename_object(old, new)
  if old == "Game" then return nil, "the Game always keeps its name" end
  if not project.valid_name(new) then return nil, "a name needs letters (and maybe numbers or _), with no spaces" end
  if self:has_object(new) and old:lower() ~= new:lower() then return nil, "there's already an object called " .. new end
  local text = self:read_code(old)
  if not text then return nil, "couldn't read " .. old end
  local ok, err = self:write_code(new, text)
  if not ok then return nil, err end
  if old ~= new then fs.remove(self:code_path(old)) end
  fs.remove(self:code_path(old) .. ".bak")
  for i, n in ipairs(self.data.objects) do if n == old then self.data.objects[i] = new end end
  return self:save()
end

function Project:delete_object(name)
  if name == "Game" then return nil, "every game needs its Game" end
  fs.remove(self:code_path(name))
  fs.remove(self:code_path(name) .. ".bak")
  for i = #self.data.objects, 1, -1 do
    if self.data.objects[i] == name then table.remove(self.data.objects, i) end
  end
  return self:save()
end

-- Every object's code, ready for the engine: { { name, text }, ... }
-- (The Tests file isn't part of the game, so it's left out.)
function Project:sources()
  local out = {}
  for _, name in ipairs(self:object_names()) do
    if name ~= "Tests" then out[#out + 1] = { name = name, text = self:read_code(name) or "" } end
  end
  return out
end

function Project:tests_source() return self:read_code("Tests") end

-- Changes whenever a code file changes on disk (for live updates).
function Project:code_stamp()
  local parts = {}
  for _, name in ipairs(self:object_names()) do
    local info = fs.getInfo(self:code_path(name))
    parts[#parts + 1] = name .. "=" .. (info and ((info.modtime or 0) .. "/" .. (info.size or 0)) or "-")
  end
  return table.concat(parts, ";")
end

-- ------------------------------------------------------------------- art ---

function Project:art_path(name, ext)
  return project.path(self.slug, project.ART .. "/" .. name .. "." .. (ext or "png"))
end

function Project:sprite_names()
  local out = {}
  for _, f in ipairs(fs.getDirectoryItems(project.path(self.slug, project.ART))) do
    local name = f:match("^(.+)%.png$")
    if name and project.valid_name(name) then out[#out + 1] = name end
  end
  table.sort(out, function(a, b) return a:lower() < b:lower() end)
  return out
end

function Project:has_sprite(name)
  return fs.getInfo(self:art_path(name), "file") ~= nil
end

-- Loads a sprite, or nil and a message.
function Project:read_sprite(name)
  local ok, strip = pcall(love.image.newImageData, self:art_path(name))
  if not ok then return nil, "couldn't read " .. name .. ".png" end
  local meta = serialize.decode(files.read(self:art_path(name, "lua")) or "") or {}
  return Sprite.from_strip(strip, meta)
end

function Project:write_sprite(name, sprite)
  if not project.valid_name(name) then return nil, "names can only have letters, numbers and _" end
  local png = sprite:to_strip():encode("png")
  local ok, err = files.write(self:art_path(name), png:getString())
  if not ok then return nil, err end
  return files.write(self:art_path(name, "lua"), serialize.encode(sprite:meta()))
end

function Project:add_sprite(name, w, h)
  if not project.valid_name(name) then
    return nil, "a name needs letters (and maybe numbers or _), with no spaces"
  end
  if self:has_sprite(name) then return nil, "there's already a sprite called " .. name end
  local s = Sprite.new(w, h)
  local ok, err = self:write_sprite(name, s)
  if not ok then return nil, err end
  return s
end

function Project:rename_sprite(old, new)
  if not project.valid_name(new) then return nil, "a name needs letters (and maybe numbers or _), with no spaces" end
  if self:has_sprite(new) and old:lower() ~= new:lower() then return nil, "there's already a sprite called " .. new end
  local s, err = self:read_sprite(old)
  if not s then return nil, err end
  local ok, werr = self:write_sprite(new, s)
  if not ok then return nil, werr end
  if old ~= new then self:delete_sprite(old) end
  return true
end

function Project:delete_sprite(name)
  for _, ext in ipairs({ "png", "lua" }) do
    fs.remove(self:art_path(name, ext))
    fs.remove(self:art_path(name, ext) .. ".bak")
  end
  return true
end

-- Every sprite's details, without loading the pictures: { Name = meta }.
function Project:sprite_metas()
  local out = {}
  for _, name in ipairs(self:sprite_names()) do
    out[name] = serialize.decode(files.read(self:art_path(name, "lua")) or "") or {}
  end
  return out
end

-- Every sprite, for the engine: { Name = { meta = ..., strip = ImageData } }
function Project:sprites()
  local out = {}
  for _, name in ipairs(self:sprite_names()) do
    local ok, strip = pcall(love.image.newImageData, self:art_path(name))
    if ok then
      local meta = serialize.decode(files.read(self:art_path(name, "lua")) or "") or {}
      out[name] = { meta = Sprite.from_strip(strip, meta):meta(), strip = strip }
    end
  end
  return out
end

-- ------------------------------------------------------------------ maps ---

function Project:map_path(name)
  return project.path(self.slug, project.MAPS .. "/" .. name .. ".lua")
end

function Project:map_names()
  local out = {}
  for _, f in ipairs(fs.getDirectoryItems(project.path(self.slug, project.MAPS))) do
    local name = f:match("^(.+)%.lua$")
    if name and project.valid_name(name) then out[#out + 1] = name end
  end
  table.sort(out, function(a, b) return a:lower() < b:lower() end)
  return out
end

function Project:has_map(name) return fs.getInfo(self:map_path(name), "file") ~= nil end

function Project:read_map(name)
  local d = serialize.decode(files.read(self:map_path(name)) or "")
  if not d then return nil, "couldn't read " .. name end
  return Map.from_data(d)
end

function Project:write_map(name, m)
  if not project.valid_name(name) then return nil, "names can only have letters, numbers and _" end
  return files.write(self:map_path(name), serialize.encode(m:data()))
end

-- The map the game starts on: the one chosen, or the first.
function Project:start_map()
  local names = self:map_names()
  for _, n in ipairs(names) do if n == self.data.start_map then return n end end
  return names[1]
end

function Project:add_map(name, w, h)
  if not project.valid_name(name) then return nil, "a name needs letters (and maybe numbers or _), with no spaces" end
  if self:has_map(name) then return nil, "there's already a map called " .. name end
  local m = Map.new(w or math.ceil(self.data.game.width / 16) * 2, h or math.ceil(self.data.game.height / 16))
  local ok, err = self:write_map(name, m)
  if not ok then return nil, err end
  return m
end

function Project:rename_map(old, new)
  if not project.valid_name(new) then return nil, "a name needs letters (and maybe numbers or _), with no spaces" end
  if self:has_map(new) and old:lower() ~= new:lower() then return nil, "there's already a map called " .. new end
  local m, err = self:read_map(old)
  if not m then return nil, err end
  local ok, werr = self:write_map(new, m)
  if not ok then return nil, werr end
  if old ~= new then fs.remove(self:map_path(old)) fs.remove(self:map_path(old) .. ".bak") end
  if self.data.start_map == old then self.data.start_map = new self:save() end
  return true
end

function Project:delete_map(name)
  fs.remove(self:map_path(name))
  fs.remove(self:map_path(name) .. ".bak")
  if self.data.start_map == name then self.data.start_map = nil self:save() end
  return true
end

-- Every map, for the engine: { Name = map data }
function Project:maps()
  local out = {}
  for _, name in ipairs(self:map_names()) do
    local d = serialize.decode(files.read(self:map_path(name)) or "")
    if d then out[name] = d end
  end
  return out
end

-- ---------------------------------------------------------------- sounds ---

function Project:sound_path(name)
  return project.path(self.slug, project.SOUNDS .. "/" .. name .. ".lua")
end

function Project:sound_names()
  local out = {}
  for _, f in ipairs(fs.getDirectoryItems(project.path(self.slug, project.SOUNDS))) do
    local name = f:match("^(.+)%.lua$")
    if name and project.valid_name(name) then out[#out + 1] = name end
  end
  table.sort(out, function(a, b) return a:lower() < b:lower() end)
  return out
end

function Project:has_sound(name) return fs.getInfo(self:sound_path(name), "file") ~= nil end

-- { kind = "effect", params = {...} } or { kind = "song", song = {...} }
function Project:read_sound(name)
  local d = serialize.decode(files.read(self:sound_path(name)) or "")
  if type(d) ~= "table" then return nil, "couldn't read " .. name end
  if d.kind == "song" then return { kind = "song", song = synth.song(d.song) } end
  return { kind = "effect", params = synth.effect(d.params) }
end

function Project:write_sound(name, snd)
  if not project.valid_name(name) then return nil, "names can only have letters, numbers and _" end
  return files.write(self:sound_path(name), serialize.encode(snd))
end

function Project:add_sound(name, kind, params)
  if not project.valid_name(name) then return nil, "a name needs letters (and maybe numbers or _), with no spaces" end
  if self:has_sound(name) then return nil, "there's already a sound called " .. name end
  local snd = kind == "song" and { kind = "song", song = synth.new_song() } or { kind = "effect", params = synth.effect(params) }
  local ok, err = self:write_sound(name, snd)
  if not ok then return nil, err end
  return snd
end

function Project:rename_sound(old, new)
  if not project.valid_name(new) then return nil, "a name needs letters (and maybe numbers or _), with no spaces" end
  if self:has_sound(new) and old:lower() ~= new:lower() then return nil, "there's already a sound called " .. new end
  local snd, err = self:read_sound(old)
  if not snd then return nil, err end
  local ok, werr = self:write_sound(new, snd)
  if not ok then return nil, werr end
  if old ~= new then fs.remove(self:sound_path(old)) fs.remove(self:sound_path(old) .. ".bak") end
  return true
end

function Project:delete_sound(name)
  fs.remove(self:sound_path(name))
  fs.remove(self:sound_path(name) .. ".bak")
  return true
end

-- Every sound, for the engine: { Name = { kind, params or song } }
function Project:sounds()
  local out = {}
  for _, name in ipairs(self:sound_names()) do
    local snd = self:read_sound(name)
    if snd then out[name] = snd end
  end
  return out
end

-- The project's folder on disk, for "Show in folder".
function Project:disk_path()
  return fs.getSaveDirectory() .. "/" .. project.path(self.slug)
end

return project
