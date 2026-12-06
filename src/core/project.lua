-- Projects: one folder each, inside "projects/" in LÖVE's save folder.
--
--   projects/<slug>/project.lua    name, dates, format, game size, object order
--   projects/<slug>/code/<Name>.lua one file per object ("Game" starts first)
--
-- The slug (folder name) never changes after creation, so renaming a
-- project is just changing its name.
local serialize = require("util.serialize")
local files = require("util.files")
local History = require("core.history")
local starter = require("core.starter")
local info = require("version")

local fs = love.filesystem

local project = {
  ROOT = "projects",
  FORMAT = 1,
  CODE = "code",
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
function Project:sources()
  local out = {}
  for _, name in ipairs(self:object_names()) do
    out[#out + 1] = { name = name, text = self:read_code(name) or "" }
  end
  return out
end

-- Changes whenever a code file changes on disk (for live updates).
function Project:code_stamp()
  local parts = {}
  for _, name in ipairs(self:object_names()) do
    local info = fs.getInfo(self:code_path(name))
    parts[#parts + 1] = name .. "=" .. (info and ((info.modtime or 0) .. "/" .. (info.size or 0)) or "-")
  end
  return table.concat(parts, ";")
end

-- The project's folder on disk, for "Show in folder".
function Project:disk_path()
  return fs.getSaveDirectory() .. "/" .. project.path(self.slug)
end

return project
