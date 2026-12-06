-- The text behind the code editor: lines, cursors (as many as you like),
-- selections and undo. No drawing here, so it's easy to test.
--
-- Positions are (line, col): line from 1, col in bytes from 0 (0 is the
-- start of the line). Each cursor ("caret") has a head (l, c) and an
-- anchor (al, ac); when they differ, the text between them is selected.
local Buffer = {}
Buffer.__index = Buffer

local INDENT = "  "
Buffer.INDENT = INDENT

local function now() return love and love.timer and love.timer.getTime() or os.clock() end

local function split(text)
  local out = {}
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do out[#out + 1] = line end
  return out
end
Buffer.split = split

local function before(l1, c1, l2, c2)
  return l1 < l2 or (l1 == l2 and c1 < c2)
end

local function order(l1, c1, l2, c2)
  if before(l2, c2, l1, c1) then return l2, c2, l1, c1 end
  return l1, c1, l2, c2
end
Buffer.order = order

local function is_cont(byte) return byte and byte >= 128 and byte < 192 end

-- How many characters are in the first `c` bytes of s.
function Buffer.chars(s, c)
  local n = 0
  for i = 1, math.min(c, #s) do
    if not is_cont(s:byte(i)) then n = n + 1 end
  end
  return n
end

-- The byte column of the n-th character boundary of s.
function Buffer.byte_col(s, n)
  if n <= 0 then return 0 end
  local count = 0
  for i = 1, #s do
    if not is_cont(s:byte(i)) then
      if count == n then return i - 1 end
      count = count + 1
    end
  end
  return #s
end

-- How text is kept: "\n" line ends, two spaces instead of tabs.
local function clean(text)
  return (tostring(text or ""):gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("\t", INDENT))
end
Buffer.clean = clean

function Buffer.new(text)
  local b = setmetatable({ undos = {}, redos = {}, version = 0, saved_version = 0 }, Buffer)
  b.lines = split(clean(text))
  b.carets = { { l = 1, c = 0, al = 1, ac = 0 } }
  return b
end

function Buffer:text() return table.concat(self.lines, "\n") end

-- Replaces everything (as one undoable change).
function Buffer:set_text(text)
  self:edit_all(function() return 1, 0, #self.lines, #self.lines[#self.lines], clean(text), 0 end, "set")
end

function Buffer:line(l) return self.lines[l] or "" end
function Buffer:count() return #self.lines end

function Buffer:clamp(l, c)
  l = math.max(1, math.min(#self.lines, l))
  c = math.max(0, math.min(#self.lines[l], c))
  -- Never stop in the middle of a character.
  local s = self.lines[l]
  while c > 0 and c < #s and is_cont(s:byte(c + 1)) do c = c - 1 end
  return l, c
end

function Buffer:get(l1, c1, l2, c2)
  l1, c1, l2, c2 = order(l1, c1, l2, c2)
  if l1 == l2 then return self.lines[l1]:sub(c1 + 1, c2) end
  local parts = { self.lines[l1]:sub(c1 + 1) }
  for l = l1 + 1, l2 - 1 do parts[#parts + 1] = self.lines[l] end
  parts[#parts + 1] = self.lines[l2]:sub(1, c2)
  return table.concat(parts, "\n")
end

-- The position just after `text` when it starts at (l, c).
local function advance(l, c, text)
  local last_nl = nil
  local n = 0
  for i = 1, #text do
    if text:byte(i) == 10 then n = n + 1 last_nl = i end
  end
  if n == 0 then return l, c + #text end
  return l + n, #text - last_nl
end
Buffer.advance = advance

-- The lowest level: replace a range with text. Returns the end of the new text.
function Buffer:raw_replace(l1, c1, l2, c2, text)
  local head = self.lines[l1]:sub(1, c1)
  local tail = self.lines[l2]:sub(c2 + 1)
  local new = split(head .. text .. tail)
  local lines = self.lines
  local removed = l2 - l1 + 1
  local added = #new
  if added == removed then
    for i = 1, added do lines[l1 + i - 1] = new[i] end
  else
    local rebuilt = {}
    for i = 1, l1 - 1 do rebuilt[i] = lines[i] end
    for i = 1, added do rebuilt[#rebuilt + 1] = new[i] end
    for i = l2 + 1, #lines do rebuilt[#rebuilt + 1] = lines[i] end
    self.lines = rebuilt
  end
  self.version = self.version + 1
  self.changed_from = math.min(self.changed_from or l1, l1)
  return advance(l1, c1, text)
end

-- Where a position ends up after an edit replaced (l1,c1)-(l2,c2) and
-- the new text ends at (el, ec).
local function shift(l, c, e)
  if before(l, c, e.l2, e.c2) then
    if before(l, c, e.l1, e.c1) then return l, c end
    return e.el, e.ec -- it was inside the replaced text
  end
  if l == e.l2 then return e.el, e.ec + (c - e.c2) end
  return l + (e.el - e.l2), c
end

local function copy_carets(carets)
  local out = {}
  for i, k in ipairs(carets) do out[i] = { l = k.l, c = k.c, al = k.al, ac = k.ac } end
  return out
end

-- Runs fn(caret, index) for every caret, from first to last in the text.
-- fn returns a range and new text: l1, c1, l2, c2, text, caret_at
-- (caret_at: where in the new text the caret goes; default the end), or
-- nil to leave that caret alone. All changes become one undo step.
function Buffer:edit_all(fn, kind)
  local carets = self.carets
  table.sort(carets, function(a, b)
    local al, ac = order(a.l, a.c, a.al, a.ac)
    local bl, bc = order(b.l, b.c, b.al, b.ac)
    return before(al, ac, bl, bc)
  end)
  local group = { kind = kind, before = copy_carets(carets), edits = {}, time = now() }
  for i, k in ipairs(carets) do
    local l1, c1, l2, c2, text, caret_at = fn(k, i)
    if l1 then
      l1, c1 = self:clamp(l1, c1)
      l2, c2 = self:clamp(l2, c2)
      l1, c1, l2, c2 = order(l1, c1, l2, c2)
      text = text or ""
      local old = self:get(l1, c1, l2, c2)
      if old ~= text then
        local el, ec = self:raw_replace(l1, c1, l2, c2, text)
        local e = { l1 = l1, c1 = c1, l2 = l2, c2 = c2, el = el, ec = ec, old = old, new = text }
        group.edits[#group.edits + 1] = e
        -- Later carets were positioned in the old text: map them through this edit.
        for j = i + 1, #carets do
          local o = carets[j]
          o.l, o.c = shift(o.l, o.c, e)
          o.al, o.ac = shift(o.al, o.ac, e)
        end
      end
      if caret_at then
        k.l, k.c = advance(l1, c1, text:sub(1, caret_at))
      else
        k.l, k.c = advance(l1, c1, text)
      end
      k.al, k.ac = k.l, k.c
      k.want = nil
    end
  end
  self:merge_carets()
  if #group.edits > 0 then
    group.after = copy_carets(self.carets)
    self:push_undo(group)
  end
  return #group.edits > 0
end

-- ------------------------------------------------------------------ undo ---

function Buffer:push_undo(group)
  self.redos = {}
  local last = self.undos[#self.undos]
  -- Typing in one go undoes in one go (but a new word after a space starts
  -- a new step, so undo doesn't throw away too much).
  if last and group.kind == "type" and last.kind == "type" and group.time - last.time < 1.5
    and #group.edits == #last.edits and not last.closed then
    for _, e in ipairs(group.edits) do last.edits[#last.edits + 1] = e end
    last.after = group.after
    last.time = group.time
    local typed = group.edits[1] and group.edits[1].new or ""
    if typed:match("^%s$") then last.closed = true end
    return
  end
  self.undos[#self.undos + 1] = group
  if #self.undos > 1000 then table.remove(self.undos, 1) end
end

-- Stops the next change merging into the last one.
function Buffer:break_undo()
  local last = self.undos[#self.undos]
  if last then last.closed = true end
end

local function apply_inverse(self, group)
  for i = #group.edits, 1, -1 do
    local e = group.edits[i]
    self:raw_replace(e.l1, e.c1, e.el, e.ec, e.old)
  end
end

local function apply_again(self, group)
  for _, e in ipairs(group.edits) do
    self:raw_replace(e.l1, e.c1, e.l2, e.c2, e.new)
  end
end

function Buffer:undo()
  local g = table.remove(self.undos)
  if not g then return false end
  apply_inverse(self, g)
  self.carets = copy_carets(g.before)
  self.redos[#self.redos + 1] = g
  return true
end

function Buffer:redo()
  local g = table.remove(self.redos)
  if not g then return false end
  apply_again(self, g)
  self.carets = copy_carets(g.after)
  g.closed = true
  self.undos[#self.undos + 1] = g
  return true
end

-- --------------------------------------------------------------- carets ---

function Buffer:has_selection(k)
  k = k or self.carets[1]
  return k.l ~= k.al or k.c ~= k.ac
end

function Buffer:selection(k)
  return order(k.al, k.ac, k.l, k.c)
end

-- The selected text of every caret, one per line.
function Buffer:selected_text()
  local parts = {}
  for _, k in ipairs(self.carets) do
    if self:has_selection(k) then parts[#parts + 1] = self:get(self:selection(k)) end
  end
  return table.concat(parts, "\n")
end

function Buffer:set_caret(l, c, extend)
  l, c = self:clamp(l, c)
  local k = self.carets[1]
  self.carets = { k }
  k.l, k.c, k.want = l, c, nil
  if not extend then k.al, k.ac = l, c end
end

function Buffer:add_caret(l, c)
  l, c = self:clamp(l, c)
  for _, k in ipairs(self.carets) do if k.l == l and k.c == c then return end end
  self.carets[#self.carets + 1] = { l = l, c = c, al = l, ac = c }
  self:merge_carets()
end

function Buffer:single_caret()
  self.carets = { self.carets[#self.carets] }
end

-- Carets that end up overlapping become one.
function Buffer:merge_carets()
  local list = self.carets
  table.sort(list, function(a, b)
    local al, ac = order(a.l, a.c, a.al, a.ac)
    local bl, bc = order(b.l, b.c, b.al, b.ac)
    return before(al, ac, bl, bc)
  end)
  local out = {}
  for _, k in ipairs(list) do
    local prev = out[#out]
    if prev then
      local _, _, pl2, pc2 = order(prev.al, prev.ac, prev.l, prev.c)
      local kl1, kc1, kl2, kc2 = order(k.al, k.ac, k.l, k.c)
      if before(kl1, kc1, pl2, pc2) or (kl1 == pl2 and kc1 == pc2 and not self:has_selection(k) and not self:has_selection(prev)) then
        local pl1, pc1 = order(prev.al, prev.ac, prev.l, prev.c)
        if before(pl2, pc2, kl2, kc2) then pl2, pc2 = kl2, kc2 end
        prev.al, prev.ac, prev.l, prev.c = pl1, pc1, pl2, pc2
        goto continue
      end
    end
    out[#out + 1] = k
    ::continue::
  end
  self.carets = out
end

-- ----------------------------------------------------------- character ---

-- The column of the next/previous character (UTF-8 aware).
function Buffer:next_col(l, c)
  local s = self.lines[l]
  if c >= #s then return c end
  c = c + 1
  while c < #s and is_cont(s:byte(c + 1)) do c = c + 1 end
  return c
end

function Buffer:prev_col(l, c)
  local s = self.lines[l]
  if c <= 0 then return 0 end
  c = c - 1
  while c > 0 and is_cont(s:byte(c + 1)) do c = c - 1 end
  return c
end

local function class(ch)
  if not ch or ch == "" then return 0 end
  if ch:match("[%w_]") or ch:byte() >= 128 then return 1 end
  if ch:match("%s") then return 0 end
  return 2
end
Buffer.class = class

-- The start of the word before (l, c), or the end of the word after it.
function Buffer:word_left(l, c)
  local s = self.lines[l]
  if c == 0 then return l > 1 and l - 1 or l, l > 1 and #self.lines[l - 1] or 0 end
  while c > 0 and class(s:sub(c, c)) == 0 do c = c - 1 end
  local k = class(s:sub(c, c))
  while c > 0 and class(s:sub(c, c)) == k and k ~= 0 do c = c - 1 end
  return l, c
end

function Buffer:word_right(l, c)
  local s = self.lines[l]
  if c >= #s then return l < #self.lines and l + 1 or l, l < #self.lines and 0 or c end
  while c < #s and class(s:sub(c + 1, c + 1)) == 0 do c = c + 1 end
  local k = class(s:sub(c + 1, c + 1))
  while c < #s and class(s:sub(c + 1, c + 1)) == k and k ~= 0 do c = c + 1 end
  return l, c
end

-- The word around (l, c): start, end columns (or nil).
function Buffer:word_at(l, c)
  local s = self.lines[l]
  local a, b = c, c
  while a > 0 and class(s:sub(a, a)) == 1 do a = a - 1 end
  while b < #s and class(s:sub(b + 1, b + 1)) == 1 do b = b + 1 end
  if a == b then return nil end
  return a, b
end

function Buffer:indent_of(l)
  return (self.lines[l] or ""):match("^ *")
end

-- ---------------------------------------------------------------- moving ---

-- how: "left" | "right" | "up" | "down" | "home" | "end" | "top" | "bottom"
-- Columns for up/down are in characters (the editor works out `want`).
function Buffer:move(how, extend, word)
  for _, k in ipairs(self.carets) do
    local has = self:has_selection(k)
    local l, c = k.l, k.c
    if not extend and has and (how == "left" or how == "right") and not word then
      local l1, c1, l2, c2 = self:selection(k)
      if how == "left" then l, c = l1, c1 else l, c = l2, c2 end
    elseif how == "left" then
      if word then l, c = self:word_left(l, c)
      elseif c > 0 then c = self:prev_col(l, c)
      elseif l > 1 then l, c = l - 1, #self.lines[l - 1] end
    elseif how == "right" then
      if word then l, c = self:word_right(l, c)
      elseif c < #self.lines[l] then c = self:next_col(l, c)
      elseif l < #self.lines then l, c = l + 1, 0 end
    elseif how == "home" then
      local ind = #self:indent_of(l)
      c = (c ~= ind) and ind or 0
    elseif how == "end" then
      c = #self.lines[l]
    elseif how == "top" then
      l, c = 1, 0
    elseif how == "bottom" then
      l, c = #self.lines, #self.lines[#self.lines]
    end
    local want = k.want
    k.l, k.c = l, c
    if how == "up" or how == "down" then
      want = want or Buffer.chars(self.lines[k.l], k.c)
      local step = how == "up" and -1 or 1
      if type(word) == "number" then step = step * word end -- page up/down
      local nl = math.max(1, math.min(#self.lines, k.l + step))
      if nl == k.l then
        k.c = step < 0 and 0 or #self.lines[nl]
      else
        k.l = nl
        k.c = Buffer.byte_col(self.lines[nl], want)
      end
      k.want = want
    else
      k.want = nil
    end
    if not extend then k.al, k.ac = k.l, k.c end
  end
  self:merge_carets()
end

function Buffer:select_all()
  self.carets = { { al = 1, ac = 0, l = #self.lines, c = #self.lines[#self.lines] } }
end

-- Selects the word at the caret, or adds the next copy of the selection
-- as another caret (Ctrl+D).
function Buffer:select_next()
  local k = self.carets[#self.carets]
  if not self:has_selection(k) then
    local a, b = self:word_at(k.l, k.c)
    if a then k.ac, k.al, k.c = a, k.l, b end
    return true
  end
  local needle = self:get(self:selection(k))
  if needle == "" or needle:find("\n") then return false end
  local _, _, l2, c2 = self:selection(k)
  local total = #self.lines
  for i = 0, total do
    local l = (l2 - 1 + i) % total + 1
    local from = (i == 0) and c2 + 1 or 1
    local s = self.lines[l]
    local at = s:find(needle, from, true)
    if at then
      for _, o in ipairs(self.carets) do
        local ol1, oc1 = self:selection(o)
        if ol1 == l and oc1 == at - 1 then return false end
      end
      self.carets[#self.carets + 1] = { al = l, ac = at - 1, l = l, c = at - 1 + #needle }
      return true
    end
  end
  return false
end

-- ---------------------------------------------------------------- typing ---

-- Types text at every caret (replacing selections).
function Buffer:insert(text, kind)
  text = clean(text)
  return self:edit_all(function(k)
    local l1, c1, l2, c2 = self:selection(k)
    return l1, c1, l2, c2, text
  end, kind or "type")
end

-- Backspace: a selection goes; otherwise one character, a word (word=true),
-- or back to the last indent step when in the spaces at the start of a line.
function Buffer:backspace(word, pairs_of)
  return self:edit_all(function(k)
    if self:has_selection(k) then return self:selection(k) end
    local l, c = k.l, k.c
    if c == 0 then
      if l == 1 then return nil end
      return l - 1, #self.lines[l - 1], l, 0, ""
    end
    if word then
      local wl, wc = self:word_left(l, c)
      return wl, wc, l, c, ""
    end
    local s = self.lines[l]
    local head = s:sub(1, c)
    if head:match("^ +$") then
      local n = ((c - 1) - (c - 1) % #INDENT)
      return l, n, l, c, ""
    end
    local pc = self:prev_col(l, c)
    -- Deleting an opening bracket also deletes the closing one right after it.
    local ch, nx = s:sub(pc + 1, c), s:sub(c + 1, c + 1)
    if pairs_of and pairs_of[ch] == nx and nx ~= "" then return l, pc, l, c + 1, "" end
    return l, pc, l, c, ""
  end, "delete")
end

function Buffer:delete(word)
  return self:edit_all(function(k)
    if self:has_selection(k) then return self:selection(k) end
    local l, c = k.l, k.c
    if c >= #self.lines[l] then
      if l == #self.lines then return nil end
      return l, c, l + 1, 0, ""
    end
    if word then
      local wl, wc = self:word_right(l, c)
      return l, c, wl, wc, ""
    end
    return l, c, l, self:next_col(l, c), ""
  end, "delete")
end

-- ---------------------------------------------------------- line tools ---

-- The lines each caret touches, without repeats: { {l1, l2}, ... }.
function Buffer:caret_lines()
  local spans = {}
  for _, k in ipairs(self.carets) do
    local l1, c1, l2, c2 = self:selection(k)
    if l2 > l1 and c2 == 0 then l2 = l2 - 1 end
    local last = spans[#spans]
    if last and l1 <= last[2] then last[2] = math.max(last[2], l2)
    else spans[#spans + 1] = { l1, l2 } end
  end
  return spans
end

-- Changes whole lines with fn(line) → new line, keeping carets sensible.
function Buffer:map_lines(fn, kind)
  local spans = self:caret_lines()
  local group = { kind = kind, before = copy_carets(self.carets), edits = {}, time = now() }
  local old_carets = copy_carets(self.carets)
  for _, span in ipairs(spans) do
    for l = span[1], span[2] do
      local old = self.lines[l]
      local new = fn(old, l)
      if new ~= old then
        local el, ec = self:raw_replace(l, 0, l, #old, new)
        group.edits[#group.edits + 1] = { l1 = l, c1 = 0, l2 = l, c2 = #old, el = el, ec = ec, old = old, new = new }
        local d = #new - #old
        for _, k in ipairs(self.carets) do
          if k.l == l then k.c = math.max(0, math.min(#new, k.c + d)) end
          if k.al == l then k.ac = math.max(0, math.min(#new, k.ac + d)) end
        end
      end
    end
  end
  if #group.edits > 0 then
    group.after = copy_carets(self.carets)
    self:push_undo(group)
    return true
  end
  self.carets = old_carets
  return false
end

function Buffer:indent()
  return self:map_lines(function(s) return s == "" and s or INDENT .. s end, "indent")
end

function Buffer:outdent()
  return self:map_lines(function(s)
    local n = math.min(#INDENT, #s:match("^ *"))
    return s:sub(n + 1)
  end, "indent")
end

-- Ctrl+/: comment lines out with "-- ", or back in.
function Buffer:toggle_comment()
  local spans = self:caret_lines()
  local all = true
  local min_ind
  for _, span in ipairs(spans) do
    for l = span[1], span[2] do
      local s = self.lines[l]
      if s:match("%S") then
        if not s:match("^%s*%-%-") then all = false end
        local ind = #s:match("^ *")
        min_ind = math.min(min_ind or ind, ind)
      end
    end
  end
  min_ind = min_ind or 0
  return self:map_lines(function(s)
    if not s:match("%S") then return s end
    if all then return (s:gsub("^(%s*)%-%- ?", "%1", 1)) end
    return s:sub(1, min_ind) .. "-- " .. s:sub(min_ind + 1)
  end, "comment")
end

-- Alt+Up/Down: moves the lines with the carets.
function Buffer:move_lines(dir)
  local spans = self:caret_lines()
  if #spans ~= 1 then return false end
  local l1, l2 = spans[1][1], spans[1][2]
  if (dir < 0 and l1 == 1) or (dir > 0 and l2 == #self.lines) then return false end
  local saved = copy_carets(self.carets)
  local group = { kind = "move", before = copy_carets(self.carets), edits = {}, time = now() }
  local block = {}
  for l = l1, l2 do block[#block + 1] = self.lines[l] end
  local a, b, text
  if dir < 0 then
    a, b = l1 - 1, l2
    text = table.concat(block, "\n") .. "\n" .. self.lines[l1 - 1]
  else
    a, b = l1, l2 + 1
    text = self.lines[l2 + 1] .. "\n" .. table.concat(block, "\n")
  end
  local old = self:get(a, 0, b, #self.lines[b])
  local el, ec = self:raw_replace(a, 0, b, #self.lines[b], text)
  group.edits[1] = { l1 = a, c1 = 0, l2 = b, c2 = #old:match("[^\n]*$"), el = el, ec = ec, old = old, new = text }
  for _, k in ipairs(saved) do k.l, k.al = k.l + dir, k.al + dir end
  self.carets = saved
  group.after = copy_carets(self.carets)
  self:push_undo(group)
  return true
end

-- Shift+Alt+Down: copies the lines with the carets below themselves.
function Buffer:duplicate_lines()
  local spans = self:caret_lines()
  if #spans ~= 1 then return false end
  local l1, l2 = spans[1][1], spans[1][2]
  local block = self:get(l1, 0, l2, #self.lines[l2])
  local n = l2 - l1 + 1
  local saved = copy_carets(self.carets)
  local e = #self.lines[l2]
  self.carets = { { l = l2, c = e, al = l2, ac = e } }
  self:edit_all(function(k) return k.l, k.c, k.l, k.c, "\n" .. block end, "duplicate")
  for _, k in ipairs(saved) do k.l, k.al = k.l + n, k.al + n end
  self.carets = saved
  self.undos[#self.undos].after = copy_carets(saved)
  return true
end
-- ------------------------------------------------------------- finding ---

local function lower(s) return s:lower() end

-- Every match of `query`: { { l = line, c1 = start col, c2 = end col }, ... }
-- opts: case (match upper/lower case exactly), word (whole words only)
function Buffer:find_all(query, opts)
  local out = {}
  if not query or query == "" or query:find("\n") then return out end
  opts = opts or {}
  local q = opts.case and query or lower(query)
  for l, s in ipairs(self.lines) do
    local hay = opts.case and s or lower(s)
    local from = 1
    while true do
      local a, b = hay:find(q, from, true)
      if not a then break end
      local ok = true
      if opts.word then
        local pre, post = s:sub(a - 1, a - 1), s:sub(b + 1, b + 1)
        ok = class(pre) ~= 1 and class(post) ~= 1
      end
      if ok then out[#out + 1] = { l = l, c1 = a - 1, c2 = b } end
      from = b + 1
      if b < a then from = a + 1 end
    end
  end
  return out
end

-- Replaces every match. Returns how many were replaced.
function Buffer:replace_all(query, replacement, opts)
  local matches = self:find_all(query, opts)
  if #matches == 0 then return 0 end
  local carets = {}
  for i, m in ipairs(matches) do carets[i] = { l = m.l, c = m.c2, al = m.l, ac = m.c1 } end
  local keep = copy_carets(self.carets)
  self.carets = carets
  self:edit_all(function(k)
    local l1, c1, l2, c2 = self:selection(k)
    return l1, c1, l2, c2, replacement
  end, "replace")
  self.carets = keep
  for _, k in ipairs(self.carets) do
    k.l, k.c = self:clamp(k.l, k.c)
    k.al, k.ac = self:clamp(k.al, k.ac)
  end
  return #matches
end

-- ----------------------------------------------------------------- saved ---

function Buffer:is_modified() return self.version ~= self.saved_version end
function Buffer:mark_saved() self.saved_version = self.version end

return Buffer
