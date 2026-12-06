-- The editor's own preferences (theme, interface size, window, recent
-- project), kept in settings.lua in LÖVE's save folder.
local serialize = require("util.serialize")
local files = require("util.files")

local settings = { file = "settings.lua" }

local DEFAULTS = {
  theme = "night",
  zoom = 1,
  code_size = 15,
  code_preview = true,
}

local data

local function load()
  if data then return end
  local text = files.read(settings.file)
  data = text and serialize.decode(text) or {}
  if type(data) ~= "table" then data = {} end
end

function settings.get(key)
  load()
  local v = data[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

function settings.set(key, value)
  load()
  if data[key] == value then return end
  data[key] = value
  settings.dirty = true
end

-- Writes changes to disk (called a moment after they happen, and on quit).
function settings.save()
  if not settings.dirty then return true end
  settings.dirty = false
  return files.write(settings.file, serialize.encode(data))
end

-- For tests: forget what's loaded.
function settings.reset(values)
  data = values or {}
  settings.dirty = false
end

return settings
