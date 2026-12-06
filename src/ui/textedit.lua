-- The text-editing part of a text box, without any drawing: the text, the
-- caret, the selection, and what each key does. Counts characters, not
-- bytes, so accents and emoji are safe.
local utf8 = require("utf8")

local Edit = {}
Edit.__index = Edit

local function len(s) return utf8.len(s) or #s end

-- Characters a..b of s (1-based, inclusive).
local function sub(s, a, b)
  local i = utf8.offset(s, a) or (#s + 1)
  local j = b and ((utf8.offset(s, b + 1) or (#s + 1)) - 1) or #s
  return s:sub(i, j)
end

local function is_word(ch) return ch ~= "" and ch:match("^[%w_]$") ~= nil end

function Edit.new(text)
  text = text or ""
  local n = len(text)
  return setmetatable({ text = text, cursor = n, anchor = n }, Edit)
end

function Edit:set(text)
  self.text = text or ""
  local n = len(self.text)
  self.cursor, self.anchor = n, n
end

function Edit:length() return len(self.text) end
function Edit:has_selection() return self.cursor ~= self.anchor end

-- The selected range: first, last (character positions, 0-based gaps).
function Edit:range()
  return math.min(self.cursor, self.anchor), math.max(self.cursor, self.anchor)
end

function Edit:selected_text()
  local a, b = self:range()
  return sub(self.text, a + 1, b)
end

function Edit:delete_selection()
  if not self:has_selection() then return false end
  local a, b = self:range()
  self.text = sub(self.text, 1, a) .. sub(self.text, b + 1)
  self.cursor, self.anchor = a, a
  return true
end

-- Types text at the caret (replacing the selection). max_len limits the
-- length in characters.
function Edit:insert(str, max_len)
  self:delete_selection()
  str = str:gsub("[\r\n]", " ")
  if max_len then
    local room = max_len - len(self.text)
    if room <= 0 then return end
    if len(str) > room then str = sub(str, 1, room) end
  end
  self.text = sub(self.text, 1, self.cursor) .. str .. sub(self.text, self.cursor + 1)
  self.cursor = self.cursor + len(str)
  self.anchor = self.cursor
end

-- Where the caret ends up after moving one word left (-1) or right (1).
function Edit:word_edge(pos, dir)
  local n = len(self.text)
  local function ch(i) return sub(self.text, i, i) end
  if dir < 0 then
    while pos > 0 and ch(pos):match("^%s$") do pos = pos - 1 end
    if pos > 0 and is_word(ch(pos)) then
      while pos > 0 and is_word(ch(pos)) do pos = pos - 1 end
    elseif pos > 0 then pos = pos - 1 end
  else
    while pos < n and ch(pos + 1):match("^%s$") do pos = pos + 1 end
    if pos < n and is_word(ch(pos + 1)) then
      while pos < n and is_word(ch(pos + 1)) do pos = pos + 1 end
    elseif pos < n then pos = pos + 1 end
  end
  return pos
end

function Edit:backspace(word)
  if self:delete_selection() then return end
  if self.cursor == 0 then return end
  self.anchor = word and self:word_edge(self.cursor, -1) or (self.cursor - 1)
  self:delete_selection()
end

function Edit:delete(word)
  if self:delete_selection() then return end
  if self.cursor >= len(self.text) then return end
  self.anchor = word and self:word_edge(self.cursor, 1) or (self.cursor + 1)
  self:delete_selection()
end

-- Moves the caret. how: "left", "right", "home", "end". extend keeps the
-- selection's other end where it is (Shift).
function Edit:move(how, extend, word)
  local n = len(self.text)
  local pos = self.cursor
  if how == "left" then
    if self:has_selection() and not extend then pos = math.min(self.cursor, self.anchor)
    else pos = word and self:word_edge(pos, -1) or math.max(0, pos - 1) end
  elseif how == "right" then
    if self:has_selection() and not extend then pos = math.max(self.cursor, self.anchor)
    else pos = word and self:word_edge(pos, 1) or math.min(n, pos + 1) end
  elseif how == "home" then pos = 0
  elseif how == "end" then pos = n end
  self.cursor = pos
  if not extend then self.anchor = pos end
end

function Edit:select_all()
  self.anchor, self.cursor = 0, len(self.text)
end

-- Selects the word around a character position (double-click).
function Edit:select_word(pos)
  local a, b = pos, pos
  while a > 0 and is_word(sub(self.text, a, a)) do a = a - 1 end
  while b < len(self.text) and is_word(sub(self.text, b + 1, b + 1)) do b = b + 1 end
  self.anchor, self.cursor = a, b
end

-- The first `count` characters (for measuring where the caret is drawn).
function Edit:before(count) return sub(self.text, 1, count) end

return Edit
