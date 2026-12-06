-- Saving files without losing them: write to a temporary file first, then
-- keep the old copy as .bak before replacing it. If anything fails halfway,
-- the last good version is still there.
local fs = love.filesystem

local files = {}

function files.read(path)
  if not fs.getInfo(path, "file") then return nil end
  return fs.read(path)
end

-- Writes `data` to `path`. Returns true, or nil and an error.
function files.write(path, data)
  local dir = path:match("^(.*)/[^/]+$")
  if dir and not fs.getInfo(dir, "directory") then
    local ok = fs.createDirectory(dir)
    if not ok then return nil, "couldn't make the folder " .. dir end
  end
  local tmp = path .. ".tmp"
  local ok, err = fs.write(tmp, data)
  if not ok then return nil, err end
  -- The temporary copy must read back the same before it replaces anything.
  if fs.read(tmp) ~= data then
    fs.remove(tmp)
    return nil, "the file didn't save correctly"
  end
  if fs.getInfo(path, "file") then
    local old = fs.read(path)
    if old then fs.write(path .. ".bak", old) end
  end
  ok, err = fs.write(path, data)
  fs.remove(tmp)
  if not ok then return nil, err end
  return true
end

-- Deletes a folder and everything in it.
function files.remove_tree(path)
  local info = fs.getInfo(path)
  if not info then return true end
  if info.type == "directory" then
    for _, name in ipairs(fs.getDirectoryItems(path)) do
      files.remove_tree(path .. "/" .. name)
    end
  end
  return fs.remove(path)
end

-- Copies a folder and everything in it.
function files.copy_tree(from, to)
  local info = fs.getInfo(from)
  if not info then return false end
  if info.type == "directory" then
    fs.createDirectory(to)
    for _, name in ipairs(fs.getDirectoryItems(from)) do
      files.copy_tree(from .. "/" .. name, to .. "/" .. name)
    end
    return true
  end
  local data = fs.read(from)
  return data ~= nil and fs.write(to, data)
end

return files
