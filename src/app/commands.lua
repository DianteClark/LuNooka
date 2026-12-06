-- Every action in the editor, in one list. Menus, keyboard shortcuts and
-- the command palette all come from here, so they never disagree.
--
--   commands.add({ id = "file.save", label = "Save", keys = "ctrl+s",
--     run = save, enabled = function() return project ~= nil end })
local commands = { list = {}, by_id = {} }

local is_mac = love.system and love.system.getOS and love.system.getOS() == "OS X"

-- "ctrl+shift+p" → { key = "p", ctrl = true, shift = true, alt = false }
function commands.parse(keys)
  local spec = { ctrl = false, shift = false, alt = false }
  for part in tostring(keys):lower():gmatch("[^+]+") do
    if part == "ctrl" or part == "shift" or part == "alt" then spec[part] = true
    elseif part == "plus" then spec.key = "+"
    else spec.key = part end
  end
  return spec
end

local NAMES = { ["return"] = "Enter", escape = "Esc", ["\\"] = "\\", ["="] = "=", ["-"] = "-", space = "Space",
  delete = "Delete", backspace = "Backspace", tab = "Tab", up = "↑", down = "↓", left = "←", right = "→" }

-- How a shortcut is shown: "Ctrl+Shift+P" (or "Cmd+Shift+P" on a Mac).
function commands.key_text(keys)
  if not keys then return nil end
  local spec = commands.parse(keys)
  local parts = {}
  if spec.ctrl then parts[#parts + 1] = is_mac and "Cmd" or "Ctrl" end
  if spec.alt then parts[#parts + 1] = is_mac and "Option" or "Alt" end
  if spec.shift then parts[#parts + 1] = "Shift" end
  local k = spec.key or ""
  parts[#parts + 1] = NAMES[k] or (#k == 1 and k:upper()) or (k:sub(1, 1):upper() .. k:sub(2))
  return table.concat(parts, "+")
end

function commands.add(def)
  assert(def.id and def.run, "a command needs an id and a run function")
  if def.keys then def.spec = commands.parse(def.keys) end
  if not commands.by_id[def.id] then commands.list[#commands.list + 1] = def end
  commands.by_id[def.id] = def
  return def
end

function commands.get(id) return commands.by_id[id] end

function commands.enabled(id)
  local c = commands.by_id[id]
  if not c then return false end
  return c.enabled == nil or c.enabled()
end

function commands.checked(id)
  local c = commands.by_id[id]
  return c and c.checked and c.checked() or false
end

-- Runs a command if it's available. Returns true if it ran.
function commands.run(id)
  local c = commands.by_id[id]
  if not c or not commands.enabled(id) then return false end
  c.run()
  return true
end

-- Runs the command bound to a key press, if any. ev: { key, ctrl, shift, alt }.
function commands.handle_key(ev)
  for _, c in ipairs(commands.list) do
    local s = c.spec
    if s and s.key == ev.key and s.ctrl == (ev.ctrl or false) and s.shift == (ev.shift or false)
      and s.alt == (ev.alt or false) then
      if commands.enabled(c.id) then
        c.run()
        return true
      end
    end
  end
  return false
end

-- How well `query` matches `text`: nil if it doesn't, otherwise a score
-- (higher is better). Letters must appear in order; matches at the start
-- of words and runs of letters score more.
function commands.fuzzy(query, text)
  query = query:lower():gsub("%s+", "")
  if query == "" then return 0 end
  local lower = text:lower()
  local score, ti, run = 0, 1, 0
  for qi = 1, #query do
    local ch = query:sub(qi, qi)
    local found = lower:find(ch, ti, true)
    if not found then return nil end
    local prev = found > 1 and lower:sub(found - 1, found - 1) or " "
    if found == ti and qi > 1 then run = run + 1 else run = 0 end
    score = score + 1 + run * 2
    if prev:match("[%s%p]") then score = score + 3 end
    if found == 1 then score = score + 2 end
    ti = found + 1
  end
  -- Shorter texts win a tie.
  return score - #lower * 0.01
end

-- Commands matching `query`, best first (only ones with a label).
function commands.search(query)
  local out = {}
  for _, c in ipairs(commands.list) do
    if c.label and not c.hidden then
      local s = commands.fuzzy(query, (c.group and (c.group .. ": ") or "") .. c.label)
      if s then out[#out + 1] = { cmd = c, score = s } end
    end
  end
  table.sort(out, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.cmd.label < b.cmd.label
  end)
  local list = {}
  for i, e in ipairs(out) do list[i] = e.cmd end
  return list
end

return commands
