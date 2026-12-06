-- Undo and redo for a project.
--
--   history:push({ label = "Paint", undo = fn, redo = fn })
--   history:set(object, "speed", 120, "Change speed")   -- the common case
--   history:undo()  history:redo()
--
-- Changes that come quickly one after another with the same `merge` key
-- (dragging a slider, typing) become one step.
local History = {}
History.__index = History

local MAX = 500
local MERGE_SECONDS = 1.0

local function now()
  return love and love.timer and love.timer.getTime() or os.clock()
end

function History.new()
  return setmetatable({ done = {}, undone = {}, version = 0, saved_version = 0 }, History)
end

-- Records a change that has already happened.
function History:push(entry)
  local last = self.done[#self.done]
  local t = now()
  if entry.merge and last and last.merge == entry.merge and t - (last.time or 0) < MERGE_SECONDS then
    -- Keep the first undo, take the newest redo.
    last.redo = entry.redo
    last.time = t
  else
    entry.time = t
    self.done[#self.done + 1] = entry
    if #self.done > MAX then table.remove(self.done, 1) end
  end
  self.undone = {}
  self.version = self.version + 1
end

-- Sets t[key] = value as an undoable change.
function History:set(t, key, value, label, merge)
  local old = t[key]
  if old == value then return end
  t[key] = value
  self:push({
    label = label or "Change",
    merge = merge,
    undo = function() t[key] = old end,
    redo = function() t[key] = value end,
  })
end

function History:can_undo() return #self.done > 0 end
function History:can_redo() return #self.undone > 0 end

-- Returns the label of what was undone, or nil.
function History:undo()
  local entry = table.remove(self.done)
  if not entry then return nil end
  entry.undo()
  entry.time = nil
  self.undone[#self.undone + 1] = entry
  self.version = self.version + 1
  return entry.label
end

function History:redo()
  local entry = table.remove(self.undone)
  if not entry then return nil end
  entry.redo()
  self.done[#self.done + 1] = entry
  self.version = self.version + 1
  return entry.label
end

function History:is_dirty() return self.version ~= self.saved_version end
function History:mark_saved() self.saved_version = self.version end

-- Something changed that isn't undoable, but still needs saving.
function History:touch() self.version = self.version + 1 end

return History
