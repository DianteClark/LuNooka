-- Projects: one folder each, inside "projects/" in LÖVE's save folder.
--
--   projects/<slug>/project.lua    name, dates, format
--
-- The slug (folder name) never changes after creation, so renaming a
-- project is just changing its name.
local serialize = require("util.serialize")
local files = require("util.files")
local History = require("core.history")
local info = require("version")

local fs = love.filesystem

local project = {
  ROOT = "projects",
  FORMAT = 1,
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
  local p = wrap(slug, { format = project.FORMAT, name = name, created = now, modified = now })
  local ok, err = p:save()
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
  return wrap(slug, data)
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

-- The project's folder on disk, for "Show in folder".
function Project:disk_path()
  return fs.getSaveDirectory() .. "/" .. project.path(self.slug)
end

return project
