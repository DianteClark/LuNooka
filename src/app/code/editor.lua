-- The code editor: colourful code, many cursors, suggestions as you type,
-- hints for the function you're in, mistakes shown on their line as you
-- type, find and replace, and numbers you can drag.
--
--   local ed = editor.new(text)
--   ed:draw(rect, { id = "code:Basket", ctx = {...}, errors = {...} })
local ui = require("ui")
local rect = require("ui.rect")
local Buffer = require("core.textbuffer")
local lex = require("core.lualex")
local docs = require("engine.docs")
local palette = require("engine.palette")
local assist = require("app.code.assist")
local settings = require("util.settings")

local theme = ui.theme
local lg = love.graphics
local chars, byte_col = Buffer.chars, Buffer.byte_col
local INDENT = Buffer.INDENT

local editor = {}
local Editor = {}
Editor.__index = Editor

local PAIRS = { ["("] = ")", ["["] = "]", ["{"] = "}", ["\""] = "\"", ["'"] = "'" }
local CLOSERS = { [")"] = true, ["]"] = true, ["}"] = true }

function editor.new(text)
  local e = setmetatable({
    buf = Buffer.new(text),
    cache = lex.new_cache(),
    sx = 0, sy = 0, ty = 0,
    blink = 0,
    errors = {},
    complete = nil,
    find = { open = false, query = "", replace = "", case = false, word = false, show_replace = false, index = 0 },
    hover = { t = 0 },
  }, Editor)
  return e
end

-- ------------------------------------------------------------- metrics ---

function editor.size() return settings.get("code_size") or 15 end

function Editor:fonts()
  local size = editor.size()
  local f = theme.font("mono", size)
  return f, theme.font("mono_bold", size), theme.font("mono_italic", size)
end

function Editor:metrics()
  local f = self:fonts()
  local lh = math.floor(f:getHeight() * 1.5 + 0.5)
  local cw = f:getWidth("M")
  return f, lh, cw
end

-- ------------------------------------------------------------- colours ---

local function token_colors()
  local c = theme.colors
  return {
    keyword = c.pink, constant = c.peach, number = c.sunflower, string = c.mint, unfinished = c.mint,
    comment = c.text_faint, op = c.text_muted, name = c.text,
    event = c.coral, def = c.sky, api = c.sky, field = c.lavender, own = c.lavender, special = c.teal,
  }
end
editor.token_colors = token_colors

local SPECIAL = { game = true, camera = true, mouse = true, math = true, string = true, table = true, self = true }

-- Works out what each name is, for its colour: { [token index] = kind }.
local function classify(line, toks)
  local out = {}
  local prev, prev2
  for i, t in ipairs(toks) do
    if t[1] == "name" then
      local w = line:sub(t[2], t[3])
      local after_dot = prev and prev[1] == "op" and (line:sub(prev[2], prev[3]) == "." or line:sub(prev[2], prev[3]) == ":")
      local after_function = prev and prev[1] == "keyword" and line:sub(prev[2], prev[3]) == "function"
      local it = docs.items[w]
      if after_function then
        local ev = false
        for _, e in ipairs(docs.EVENTS) do if e == w then ev = true end end
        out[i] = ev and "event" or "def"
      elseif after_dot then
        local base = prev2 and line:sub(prev2[2], prev2[3])
        if base == "game" then out[i] = "own"
        elseif it and (it.kind == "method") then out[i] = "api"
        elseif it and it.kind == "field" then out[i] = "field"
        else out[i] = "field" end
      elseif SPECIAL[w] then out[i] = "special"
      elseif it then
        if it.kind == "field" then out[i] = "field"
        elseif it.kind == "event" then out[i] = "event"
        elseif it.kind == "value" then out[i] = "special"
        else out[i] = "api" end
      end
    end
    if t[1] ~= "space" then prev2, prev = prev, t end
  end
  return out
end
editor.classify = classify

-- ------------------------------------------------------------ positions ---

function Editor:text_origin(r)
  local f, lh, cw = self:metrics()
  local digits = math.max(2, #tostring(self.buf:count()))
  local gutter = math.floor(digits * cw + cw * 2.5)
  return r.x + gutter + math.floor(cw * 0.8), r.y + math.floor(lh * 0.35), gutter
end

function Editor:pos_at(r, mx, my)
  local f, lh, cw = self:metrics()
  local x0, y0 = self:text_origin(r)
  local l = math.floor((my - y0 + self.sy) / lh) + 1
  l = math.max(1, math.min(self.buf:count(), l))
  local n = math.floor((mx - x0 + self.sx) / cw + 0.5)
  return l, byte_col(self.buf:line(l), math.max(0, n))
end

function Editor:xy_of(r, l, c)
  local f, lh, cw = self:metrics()
  local x0, y0 = self:text_origin(r)
  return x0 + chars(self.buf:line(l), c) * cw - self.sx, y0 + (l - 1) * lh - self.sy
end

function Editor:ensure_visible(r)
  local f, lh, cw = self:metrics()
  local k = self.buf.carets[#self.buf.carets]
  local _, _, gutter = self:text_origin(r)
  local top = (k.l - 1) * lh
  local view_h = r.h - lh
  if top < self.ty then self.ty = top end
  if top + lh > self.ty + view_h then self.ty = top + lh - view_h end
  self.ty = math.max(0, self.ty)
  local x = chars(self.buf:line(k.l), k.c) * cw
  local view_w = r.w - gutter - cw * 3
  if x < self.sx then self.sx = math.max(0, x - cw * 4) end
  if x > self.sx + view_w then self.sx = x - view_w + cw * 4 end
end

-- ---------------------------------------------------------- the clever bits ---

local function opens_block(before_caret)
  local t = before_caret:gsub("%-%-.*$", ""):match("^(.-)%s*$")
  if t:match("%f[%w]then$") or t:match("%f[%w]do$") then return "end" end
  if t:match("%f[%w]function%s*[%w_%.:]*%s*%b()$") then return "end" end
  if t:match("^%s*repeat$") then return "until" end
  if t:match("%f[%w]else$") then return "" end
  if t:match("[%(%{%[]$") then return "" end
  return nil
end
editor.opens_block = opens_block

-- True if the block that starts on line l (indent `ind`) already has a body or an end.
function Editor:block_closed(l, ind)
  local b = self.buf
  for n = l + 1, b:count() do
    local s = b:line(n)
    if s:match("%S") then
      local i = #s:match("^ *")
      if i > #ind then return true end
      if i == #ind and (s:match("^%s*end%f[^%w_]") or s:match("^%s*until%f[^%w_]") or s:match("^%s*else")) then return true end
      return false
    end
  end
  return false
end

-- Enter: keeps the indent, steps in after `then`/`do`/`function(...)`,
-- and adds the matching `end` when it's missing.
function Editor:newline()
  local b = self.buf
  if #b.carets > 1 then
    b:edit_all(function(k)
      local l1, c1, l2, c2 = b:selection(k)
      return l1, c1, l2, c2, "\n" .. b:indent_of(l1)
    end, "newline")
    return
  end
  local k = b.carets[1]
  local l1, c1, l2, c2 = b:selection(k)
  local line = b:line(l1)
  local ind = b:indent_of(l1)
  local before, after = line:sub(1, c1), b:line(l2):sub(c2 + 1)
  local closer = opens_block(before)
  local text, caret_at = "\n" .. ind, nil
  if closer then
    local inner = ind .. INDENT
    local pc, nc = before:sub(-1), after:sub(1, 1)
    if PAIRS[pc] and PAIRS[pc] == nc and CLOSERS[nc] then
      text = "\n" .. inner .. "\n" .. ind
      caret_at = 1 + #inner
    elseif closer ~= "" and after:match("^[%)%]}%s,;]*$") and not self:block_closed(l1, ind) then
      text = "\n" .. inner .. "\n" .. ind .. closer
      caret_at = 1 + #inner
    else
      text = "\n" .. inner
    end
  end
  -- Spaces right after the caret don't carry onto the new line.
  local trim = #(after:match("^ *"))
  b:edit_all(function() return l1, c1, l2, c2 + trim, text, caret_at end, "newline")
end

-- Typing a character, with matching brackets and quotes.
function Editor:type_text(t)
  local b = self.buf
  if #t ~= 1 then
    b:insert(t)
    return
  end
  local close = PAIRS[t]
  b:edit_all(function(k)
    local l1, c1, l2, c2 = b:selection(k)
    local line = b:line(k.l)
    local nx = line:sub(k.c + 1, k.c + 1)
    local pv = line:sub(k.c, k.c)
    local has = b:has_selection(k)
    if has and close then
      -- Wrap the selection: (selected)
      return l1, c1, l2, c2, t .. b:get(l1, c1, l2, c2) .. close, #t + #b:get(l1, c1, l2, c2)
    end
    if not has and (CLOSERS[t] or t == "\"" or t == "'") and nx == t then
      -- Typing the closer that's already there just steps over it.
      if t ~= "\"" and t ~= "'" or self:inside_string(k.l, k.c) then
        return k.l, k.c, k.l, k.c + 1, t
      end
    end
    if not has and close then
      local quote = t == "\"" or t == "'"
      local ok = nx == "" or nx:match("[%s%)%]},;]")
      if quote and (pv:match("[%w_]") or self:inside_string(k.l, k.c)) then ok = false end
      if ok then return k.l, k.c, k.l, k.c, t .. close, 1 end
    end
    return l1, c1, l2, c2, t
  end, "type")
  self:auto_dedent()
end

function Editor:inside_string(l, c)
  local toks = lex.line(self.buf:line(l):sub(1, c), self.cache.states[l] or "")
  local last = toks[#toks]
  return last and last[1] == "unfinished"
end

-- Typing `end`, `else`, `elseif` or `until` lines it up with its block.
function Editor:auto_dedent()
  local b = self.buf
  if #b.carets ~= 1 then return end
  local k = b.carets[1]
  local line = b:line(k.l)
  if k.c ~= #line then return end
  local word = line:match("^%s*(%a+)$")
  if not (word == "end" or word == "else" or word == "elseif" or word == "until") then return end
  local prev
  for n = k.l - 1, 1, -1 do
    if b:line(n):match("%S") then prev = n break end
  end
  if not prev then return end
  local pind = b:indent_of(prev)
  local target = pind
  if not opens_block(b:line(prev)) then target = pind:sub(#INDENT + 1) end
  local cur = b:indent_of(k.l)
  if #target < #cur then
    b:edit_all(function() return k.l, 0, k.l, #cur, target, #target + #word end, "type")
    k = b.carets[1]
    k.c, k.ac = #b:line(k.l), #b:line(k.l)
  end
end

-- ----------------------------------------------------------- suggestions ---

function Editor:refresh_complete(ctx, forced)
  local b = self.buf
  if #b.carets ~= 1 or b:has_selection() then self.complete = nil return end
  local k = b.carets[1]
  local res = assist.complete(b.lines, k.l, k.c, self:ctx_for(ctx, k.l), forced)
  if res and #res.items > 0 then
    local old = self.complete
    res.index = 1
    if old and old.items[old.index] then
      for i, it in ipairs(res.items) do if it.label == old.items[old.index].label then res.index = i end end
    end
    res.line = k.l
    res.scroll = 0
    self.complete = res
  else
    self.complete = nil
  end
end

function Editor:ctx_for(ctx, l)
  ctx = ctx or {}
  local out = { objects = ctx.objects, game_fields = ctx.game_fields, sprites = ctx.sprites, anims = ctx.anims, maps = ctx.maps,
    effects = ctx.effects, songs = ctx.songs,
    state = self.cache.states[l] or "", events_used = {} }
  for _, o in ipairs(assist.outline(self.buf.lines)) do out.events_used[o.name] = true end
  return out
end

function Editor:accept_complete()
  local cpl = self.complete
  if not cpl then return false end
  local it = cpl.items[cpl.index]
  if not it then return false end
  local b = self.buf
  local k = b.carets[1]
  local line = b:line(k.l)
  local to = k.c
  -- Replace the rest of the word too, so nothing is doubled up.
  if cpl.kind == "string" then
    while to < #line and not line:sub(to + 1, to + 1):match("[\"']") do to = to + 1 end
  else
    while to < #line and line:sub(to + 1, to + 1):match("[%w_]") do to = to + 1 end
  end
  b:break_undo()
  b:edit_all(function() return k.l, cpl.from, k.l, to, it.insert, it.caret_at end, "complete")
  b:break_undo()
  self.complete = nil
  return true
end

-- ----------------------------------------------------------------- find ---

function Editor:matches()
  local f = self.find
  if f.cached_v == self.buf.version and f.cached_q == f.query and f.cached_o == tostring(f.case) .. tostring(f.word) then
    return f.cached
  end
  f.cached = self.buf:find_all(f.query, { case = f.case, word = f.word })
  f.cached_v, f.cached_q, f.cached_o = self.buf.version, f.query, tostring(f.case) .. tostring(f.word)
  return f.cached
end

-- Moves to the next (dir = 1) or previous (-1) match after the caret.
function Editor:find_next(dir)
  local list = self:matches()
  if #list == 0 then self.find.index = 0 return false end
  local k = self.buf.carets[1]
  local l1, c1, l2, c2 = self.buf:selection(k)
  local pick
  if dir > 0 then
    for i, m in ipairs(list) do
      if m.l > l2 or (m.l == l2 and m.c1 >= c2) then pick = i break end
    end
    pick = pick or 1
  else
    for i = #list, 1, -1 do
      local m = list[i]
      if m.l < l1 or (m.l == l1 and m.c2 <= c1) then pick = i break end
    end
    pick = pick or #list
  end
  local m = list[pick]
  self.buf.carets = { { al = m.l, ac = m.c1, l = m.l, c = m.c2 } }
  self.find.index = pick
  self.want_visible = true
  return true
end

function Editor:open_find(replace)
  local f = self.find
  f.open = true
  f.show_replace = replace or f.show_replace
  local sel = self.buf:selected_text()
  if sel ~= "" and not sel:find("\n") then f.query = sel end
  f.focus_query = true
end

-- ------------------------------------------------------------ number drag ---

-- The number under (l, c): first col, last col, text — or nil.
function Editor:number_at(l, c)
  local line = self.buf:line(l)
  for _, t in ipairs(self.cache.tokens[l] or {}) do
    if t[1] == "number" and c >= t[2] - 1 and c <= t[3] then
      local a = t[2]
      if line:sub(a - 1, a - 1) == "-" then a = a - 1 end
      return a - 1, t[3], line:sub(a, t[3])
    end
  end
end

-- ------------------------------------------------------------------ keys ---

function Editor:handle_key(ev, r, opts)
  local b = self.buf
  local key = ev.key
  local cpl = self.complete
  -- The suggestion list gets the first say.
  if cpl then
    local n = #cpl.items
    if key == "down" then cpl.index = cpl.index % n + 1 return end
    if key == "up" then cpl.index = (cpl.index - 2) % n + 1 return end
    if key == "pagedown" then cpl.index = math.min(n, cpl.index + 8) return end
    if key == "pageup" then cpl.index = math.max(1, cpl.index - 8) return end
    if key == "escape" then self.complete = nil return end
    if key == "tab" or key == "return" or key == "kpenter" then
      local it = cpl.items[cpl.index]
      local typed = b:line(b.carets[1].l):sub(cpl.from + 1, b.carets[1].c)
      -- Enter on something already typed in full is just a new line.
      if not (key ~= "tab" and it and it.insert == typed) then
        self:accept_complete()
        self.want_visible = true
        self.changed_by_key = true
        return
      end
      self.complete = nil
    end
  end
  local ctrl, shift, alt = ev.ctrl, ev.shift, ev.alt
  local moved, edited = false, false
  local function mv(how, word) b:move(how, shift, word) moved = true end
  if key == "left" then mv("left", ctrl)
  elseif key == "right" then mv("right", ctrl)
  elseif key == "up" and alt and shift then edited = b:duplicate_lines() or true
  elseif key == "down" and alt and shift then edited = b:duplicate_lines() or true
  elseif key == "up" and alt then edited = b:move_lines(-1) or true
  elseif key == "down" and alt then edited = b:move_lines(1) or true
  elseif key == "up" and ctrl then self.ty = math.max(0, self.ty - select(2, self:metrics()))
  elseif key == "down" and ctrl then self.ty = self.ty + select(2, self:metrics())
  elseif key == "up" then mv("up")
  elseif key == "down" then mv("down")
  elseif key == "home" then mv(ctrl and "top" or "home")
  elseif key == "end" then mv(ctrl and "bottom" or "end")
  elseif key == "pageup" or key == "pagedown" then
    local _, lh = self:metrics()
    local page = math.max(1, math.floor(r.h / lh) - 2)
    b:move(key == "pageup" and "up" or "down", shift, page)
    self.ty = math.max(0, self.ty + (key == "pageup" and -1 or 1) * page * lh)
    moved = true
  elseif key == "return" or key == "kpenter" then
    if ctrl then
      -- A new line below (or above, with Shift), wherever the caret is.
      b:single_caret()
      local k = b.carets[1]
      local ind = b:indent_of(k.l)
      if shift then
        b:set_caret(k.l, 0)
        b:edit_all(function() return k.l, 0, k.l, 0, ind .. "\n", #ind end, "newline")
      else
        b:set_caret(k.l, #b:line(k.l))
        self:newline()
      end
    else
      self:newline()
    end
    edited = true
  elseif key == "backspace" then b:backspace(ctrl, PAIRS) edited = true
  elseif key == "delete" then
    if shift then b:delete() else b:delete(ctrl) end
    edited = true
  elseif key == "tab" then
    local multi = false
    for _, k in ipairs(b.carets) do if k.l ~= k.al then multi = true end end
    if shift then b:outdent()
    elseif multi then b:indent()
    else
      b:edit_all(function(k)
        local l1, c1, l2, c2 = b:selection(k)
        local col = chars(b:line(l1), c1)
        return l1, c1, l2, c2, (" "):rep(#INDENT - col % #INDENT)
      end, "type")
    end
    edited = true
  elseif key == "escape" then
    if self.find.open then self.find.open = false
    elseif #b.carets > 1 then b:single_caret()
    else
      local k = b.carets[1]
      k.al, k.ac = k.l, k.c
    end
  elseif ctrl then
    if key == "a" then b:select_all()
    elseif key == "c" or key == "x" then
      local text = b:selected_text()
      local whole_line = false
      if text == "" then
        -- Nothing selected: copy (or cut) the whole line.
        local k = b.carets[1]
        text = b:line(k.l) .. "\n"
        whole_line = true
        if key == "x" then
          local l = k.l
          if b:count() == 1 then b:edit_all(function() return 1, 0, 1, #b:line(1), "" end, "cut")
          elseif l < b:count() then b:edit_all(function() return l, 0, l + 1, 0, "" end, "cut")
          else b:edit_all(function() return l - 1, #b:line(l - 1), l, #b:line(l), "" end, "cut") end
          edited = true
        end
      elseif key == "x" then
        b:insert("", "cut")
        edited = true
      end
      love.system.setClipboardText(text)
      self.line_clip = whole_line and text or nil
    elseif key == "v" then
      local text = Buffer.clean(love.system.getClipboardText() or "")
      if self.line_clip == text and not b:has_selection() and #b.carets == 1 then
        -- A copied whole line goes in above the caret's line.
        local l = b.carets[1].l
        local c = b.carets[1].c
        b:edit_all(function() return l, 0, l, 0, text end, "paste")
        b:set_caret(l + 1, c)
      elseif #b.carets > 1 and select(2, text:gsub("\n", "")) == #b.carets - 1 then
        -- One line per caret.
        local parts = Buffer.split(text)
        b:edit_all(function(k, i)
          local l1, c1, l2, c2 = b:selection(k)
          return l1, c1, l2, c2, parts[i]
        end, "paste")
      else
        b:insert(text, "paste")
      end
      b:break_undo()
      edited = true
    elseif key == "z" and not shift then b:undo() edited = true
    elseif key == "y" or (key == "z" and shift) then b:redo() edited = true
    elseif key == "d" then b:select_next() moved = true
    elseif key == "l" then
      local k = b.carets[#b.carets]
      k.al, k.ac = k.l, 0
      if k.l < b:count() then k.l, k.c = k.l + 1, 0 else k.c = #b:line(k.l) end
      moved = true
    elseif key == "k" and shift then
      local k = b.carets[1]
      local l = k.l
      b:single_caret()
      if b:count() == 1 then b:edit_all(function() return 1, 0, 1, #b:line(1), "" end, "delete")
      elseif l < b:count() then b:edit_all(function() return l, 0, l + 1, 0, "" end, "delete")
      else b:edit_all(function() return l - 1, #b:line(l - 1), l, #b:line(l), "" end, "delete") end
      edited = true
    elseif key == "/" then b:toggle_comment() edited = true
    elseif key == "]" then b:indent() edited = true
    elseif key == "[" then b:outdent() edited = true
    elseif key == "space" then self:refresh_complete(opts.ctx, true)
    elseif key == "f" and not shift then self:open_find(false)
    elseif key == "h" then self:open_find(true)
    elseif key == "g" and opts.on_goto_line then opts.on_goto_line()
    elseif opts.on_key then opts.on_key(ev)
    end
  elseif key == "f3" then self:find_next(shift and -1 or 1)
  end
  if moved or edited then
    self.want_visible = true
    self.blink = 0
  end
  if moved and not edited then self.complete = nil end
  if edited then
    self.changed_by_key = true
    if self.complete then self:refresh_complete(opts.ctx) end
  end
end

-- --------------------------------------------------------------- drawing ---

local function wavy(x1, x2, y, color)
  lg.setColor(color)
  lg.setLineWidth(1.2)
  local pts = {}
  local step = 3
  local i = 0
  for x = x1, x2, step do
    pts[#pts + 1] = x
    pts[#pts + 1] = y + ((i % 2 == 0) and 0 or 2)
    i = i + 1
  end
  if #pts >= 4 then lg.line(pts) end
  lg.setLineWidth(1)
end

-- Finds the bracket matching the one at (l, c) (c is the column before it).
function Editor:match_bracket(l, c)
  local b = self.buf
  local line = b:line(l)
  local ch = line:sub(c + 1, c + 1)
  local open = { ["("] = ")", ["["] = "]", ["{"] = "}" }
  local close = { [")"] = "(", ["]"] = "[", ["}"] = "{" }
  local function code_at(ll, i)
    for _, t in ipairs(self.cache.tokens[ll] or {}) do
      if i >= t[2] and i <= t[3] then return t[1] == "op" end
    end
    return false
  end
  if open[ch] and code_at(l, c + 1) then
    local depth = 0
    for ll = l, math.min(b:count(), l + 400) do
      local s = b:line(ll)
      for i = (ll == l and c + 1 or 1), #s do
        local x = s:sub(i, i)
        if (x == ch or x == open[ch]) and code_at(ll, i) then
          depth = depth + (x == ch and 1 or -1)
          if depth == 0 then return ll, i - 1 end
        end
      end
    end
  elseif close[ch] and code_at(l, c + 1) then
    local depth = 0
    for ll = l, math.max(1, l - 400), -1 do
      local s = b:line(ll)
      for i = (ll == l and c + 1 or #s), 1, -1 do
        local x = s:sub(i, i)
        if (x == ch or x == close[ch]) and code_at(ll, i) then
          depth = depth + (x == ch and 1 or -1)
          if depth == 0 then return ll, i - 1 end
        end
      end
    end
  end
end

-- opts: id, ctx, errors ({ line, title, text, runtime }), on_change,
--       on_goto_line, on_open_object(name), readonly
function Editor:draw(r, opts)
  opts = opts or {}
  local c = theme.colors
  local m = theme.m
  local b = self.buf
  local id = ui.id(opts.id or "editor")
  self.id = id
  local f, fb, fi = self:fonts()
  local _, lh, cw = self:metrics()

  -- Find bar along the top, when open.
  local area = rect.copy(r)
  if self.find.open then
    local fr = rect.cut_top(area, (self.find.show_replace and 2 or 1) * (m.row + 6) + 8)
    self:draw_find(fr, opts)
  end
  local x0, y0, gutter = self:text_origin(area)
  if self.focus_after_find then
    self.focus_after_find = false
    ui.set_focus(id)
  end
  local focused = ui.focus == id
  if focused then ui.keep_focus(id) end

  -- ---- keyboard ----
  local version_before = b.version
  if focused then
    local typed = ui.input.text
    if typed ~= "" then
      ui.input.text = ""
      for _, ch in typed:gmatch("()([%z\1-\127\194-\244][\128-\191]*)") do
        self:type_text(ch)
        if ch:match("[%w_%.\"'%(,{ ]") then self.wants_complete = ch end
      end
      self.want_visible = true
      self.blink = 0
      self.changed_by_key = true
    end
    while true do
      local ev = ui.pop_key()
      if not ev then break end
      self:handle_key(ev, area, opts)
    end
    if self.wants_complete then
      local ch = self.wants_complete
      self.wants_complete = nil
      if ch == " " then
        -- A space only opens suggestions for ability options: use("x", { |
        if self.complete then self:refresh_complete(opts.ctx) end
        local k = b.carets[1]
        local head = b:line(k.l):sub(1, k.c)
        if head:match("[{,]%s$") then self:refresh_complete(opts.ctx) end
      else
        self:refresh_complete(opts.ctx)
      end
    end
  end

  -- ---- mouse ----
  local text_r = rect.new(area.x, area.y, area.w, area.h)
  local hovered, pressed, _, held = ui.interact(id, text_r)
  local mx, my = ui.input.mx, ui.input.my
  local alt = love.keyboard.isDown("lalt", "ralt")
  local ctrl = love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui")
  if hovered then ui.set_cursor(mx < area.x + gutter and "arrow" or "ibeam") end
  if pressed then
    ui.set_focus(id)
    self.complete = nil
    local l, col = self:pos_at(area, mx, my)
    self.press = { l = l, c = col, scrub = nil, moved = false }
    local num_a, num_b, num_text = self:number_at(l, col)
    if alt and num_a then
      self:start_scrub(l, num_a, num_text)
      self.press.scrub = true
    elseif ctrl and opts.on_open_object then
      -- Ctrl+click on an object's name opens it.
      local tok
      for _, t in ipairs(self.cache.tokens[l] or {}) do
        if t[1] == "string" and col >= t[2] and col < t[3] then tok = b:line(l):sub(t[2] + 1, t[3] - 1) end
      end
      if tok and opts.on_open_object(tok) then self.press = nil return end
      b:set_caret(l, col)
    elseif mx < area.x + gutter then
      -- Clicking a line number selects the line.
      b.carets = { { al = l, ac = 0, l = math.min(l + 1, b:count()), c = l < b:count() and 0 or #b:line(l) } }
    elseif alt then
      b:add_caret(l, col)
    elseif ui.input.presses == 2 then
      local a, z = b:word_at(l, col)
      if a then b.carets = { { al = l, ac = a, l = l, c = z } } else b:set_caret(l, col) end
      self.press.word = true
    elseif ui.input.presses >= 3 then
      b.carets = { { al = l, ac = 0, l = math.min(l + 1, b:count()), c = l < b:count() and 0 or #b:line(l) } }
      self.press.line = true
    else
      b:set_caret(l, col, love.keyboard.isDown("lshift", "rshift"))
    end
    self.blink = 0
  end
  if held and self.press then
    local p = self.press
    if p.scrub then
      -- (the number is changed below, in update_scrub)
    elseif not alt and ui.drag_distance() > 2 then
      local l, col = self:pos_at(area, mx, my)
      local k = b.carets[#b.carets]
      if p.word then
        local a, z = b:word_at(l, col)
        if Buffer.order(l, col, k.al, k.ac) == l and (l < k.al or col < k.ac) then
          k.l, k.c = l, a or col
        else
          k.l, k.c = l, z or col
        end
      elseif not p.line then
        k.l, k.c = l, col
      end
      -- Dragging past the edge scrolls.
      if my < area.y then self.ty = math.max(0, self.ty - lh * 0.5) end
      if my > area.y + area.h then self.ty = self.ty + lh * 0.5 end
    end
  elseif self.press and not held then
    self.press = nil
  end
  self:update_scrub(mx)

  -- ---- wheel ----
  if hovered and ui.input.wheel_y ~= 0 then
    if ctrl then
      local size = math.max(10, math.min(28, editor.size() + (ui.input.wheel_y > 0 and 1 or -1)))
      settings.set("code_size", size)
    elseif love.keyboard.isDown("lshift", "rshift") then
      self.sx = math.max(0, self.sx - ui.input.wheel_y * cw * 6)
    else
      self.ty = self.ty - ui.input.wheel_y * lh * 3
    end
    ui.input.wheel_y = 0
    self.complete = nil
  end
  if ui.input.wheel_x ~= 0 and hovered then
    self.sx = math.max(0, self.sx - ui.input.wheel_x * cw * 6)
    ui.input.wheel_x = 0
  end

  if self.want_visible then
    self:ensure_visible(area)
    self.want_visible = false
  end
  local max_y = math.max(0, (b:count() - 1) * lh)
  self.ty = math.max(0, math.min(max_y, self.ty))
  self.sy = self.sy + (self.ty - self.sy) * math.min(1, ui.dt * 20)
  if math.abs(self.ty - self.sy) < 0.5 then self.sy = self.ty end
  self.blink = self.blink + ui.dt

  lex.update(self.cache, b.lines)
  if b.version ~= version_before or self.changed_by_key then
    self.changed_by_key = false
    if opts.on_change then opts.on_change(self) end
  end

  -- ---- paint ----
  ui.draw_rect(area, c.surface, m.radius)
  ui.push_clip(area)
  local first = math.max(1, math.floor(self.sy / lh) + 1)
  local last = math.min(b:count(), first + math.ceil(area.h / lh) + 1)
  local primary = b.carets[#b.carets]
  local colors = token_colors()

  -- Gutter.
  lg.setColor(theme.mix(c.surface, c.panel, 0.5))
  lg.rectangle("fill", area.x, area.y, gutter, area.h)
  local err_by_line = {}
  for _, e in ipairs(opts.errors or self.errors or {}) do
    if e.line and not err_by_line[e.line] then err_by_line[e.line] = e end
  end

  -- Selections, find matches and the current line, under the text.
  local selections = {}
  for _, k in ipairs(b.carets) do
    if b:has_selection(k) then selections[#selections + 1] = { b:selection(k) } end
  end
  local find_list = (self.find.open and self.find.query ~= "") and self:matches() or {}
  local find_by_line = {}
  for i, mt in ipairs(find_list) do
    if mt.l >= first and mt.l <= last then
      find_by_line[mt.l] = find_by_line[mt.l] or {}
      table.insert(find_by_line[mt.l], { mt, i })
    end
  end
  -- The word under the caret, everywhere it appears on screen.
  local same_word
  if #selections == 0 then
    local a, z = b:word_at(primary.l, primary.c)
    if a then
      same_word = b:line(primary.l):sub(a + 1, z)
      if lex.KEYWORDS[same_word] or #same_word < 2 then same_word = nil end
    end
  end

  local bl, bc = nil, nil
  if #selections == 0 then
    bl, bc = self:match_bracket(primary.l, primary.c)
    local here_c = primary.c
    if not bl and primary.c > 0 then
      bl, bc = self:match_bracket(primary.l, primary.c - 1)
      here_c = primary.c - 1
    end
    if bl then self.bracket = { primary.l, here_c, bl, bc } else self.bracket = nil end
  end

  for l = first, last do
    local y = y0 + (l - 1) * lh - self.sy
    local line = b:line(l)
    local is_current = false
    for _, k in ipairs(b.carets) do if k.l == l then is_current = true end end
    if is_current and #selections == 0 then
      lg.setColor(theme.alpha(c.text, 0.045))
      lg.rectangle("fill", area.x + gutter, y, area.w - gutter, lh)
    end
    local e = err_by_line[l]
    if e then
      lg.setColor(theme.alpha(c.danger, 0.09))
      lg.rectangle("fill", area.x + gutter, y, area.w - gutter, lh)
    end
    -- Line number.
    local num_col = is_current and c.text_muted or theme.alpha(c.text_faint, 0.7)
    lg.setFont(f)
    lg.setColor(num_col)
    local ns = tostring(l)
    lg.print(ns, area.x + gutter - cw * 1.2 - f:getWidth(ns), y + (lh - f:getHeight()) / 2)
    if e then
      lg.setColor(c.danger)
      lg.circle("fill", area.x + cw * 0.8, y + lh / 2, 3.5, 16)
    end
    -- Indent guides.
    local ind = #line:match("^ *")
    if not line:match("%S") then
      local nxt = l + 1
      while nxt <= b:count() and not b:line(nxt):match("%S") do nxt = nxt + 1 end
      ind = nxt <= b:count() and #b:line(nxt):match("^ *") or 0
    end
    lg.setColor(theme.alpha(c.text, 0.07))
    for g = #INDENT, ind - 1, #INDENT do
      local gx = math.floor(x0 + g * cw - self.sx) + 0.5
      if gx > area.x + gutter then lg.line(gx, y, gx, y + lh) end
    end
    -- Find matches.
    for _, pair in ipairs(find_by_line[l] or {}) do
      local mt, i = pair[1], pair[2]
      local xa = x0 + chars(line, mt.c1) * cw - self.sx
      local xb = x0 + chars(line, mt.c2) * cw - self.sx
      lg.setColor(theme.alpha(c.sunflower, i == self.find.index and 0.55 or 0.22))
      lg.rectangle("fill", xa, y + 2, xb - xa, lh - 4, 3, 3)
    end
    -- Selections.
    for _, s in ipairs(selections) do
      local l1, c1, l2, c2 = s[1], s[2], s[3], s[4]
      if l >= l1 and l <= l2 then
        local ca = l == l1 and c1 or 0
        local cb = l == l2 and c2 or #line
        local xa = x0 + chars(line, ca) * cw - self.sx
        local xb = x0 + chars(line, cb) * cw - self.sx + ((l ~= l2) and cw * 0.5 or 0)
        lg.setColor(c.selection)
        lg.rectangle("fill", xa, y, math.max(2, xb - xa), lh, 2, 2)
      end
    end
    -- Brackets that belong together.
    if self.bracket then
      local br = self.bracket
      for _, p in ipairs({ { br[1], br[2] }, { br[3], br[4] } }) do
        if p[1] == l then
          local bx = x0 + chars(line, p[2]) * cw - self.sx
          lg.setColor(theme.alpha(c.sky, 0.35))
          lg.rectangle("line", bx + 0.5, y + 2.5, cw - 1, lh - 5, 2, 2)
        end
      end
    end

    -- The text, token by token.
    local toks = self.cache.tokens[l] or {}
    local kinds = classify(line, toks)
    local ty = y + (lh - f:getHeight()) / 2
    for i, t in ipairs(toks) do
      if t[1] ~= "space" then
        local s = line:sub(t[2], t[3])
        local tx = x0 + chars(line, t[2] - 1) * cw - self.sx
        local kind = kinds[i] or t[1]
        local font = f
        if t[1] == "keyword" or kind == "event" or kind == "def" then font = fb
        elseif t[1] == "comment" then font = fi end
        if same_word and t[1] == "name" and s == same_word then
          lg.setColor(theme.alpha(c.text, 0.08))
          lg.rectangle("fill", tx - 1, y + 2, #s * cw + 2, lh - 4, 3, 3)
        end
        lg.setFont(font)
        lg.setColor(colors[kind] or colors[t[1]] or c.text)
        lg.print(s, math.floor(tx), math.floor(ty))
        -- A colour's name gets a stripe of that colour under it.
        if t[1] == "string" then
          local col = palette.resolve(s:sub(2, -2))
          if col and #s > 3 then
            lg.setColor(col[1], col[2], col[3], 1)
            lg.rectangle("fill", math.floor(tx + cw), math.floor(y + lh - 4), (chars(s, #s) - 2) * cw, 2.5, 1, 1)
          end
        elseif t[1] == "unfinished" then
          wavy(tx, tx + chars(s, #s) * cw, y + lh - 4, theme.alpha(c.warning, 0.8))
        end
      end
    end
    -- The mistake on this line, right next to it.
    if e then
      local tx1 = x0 + #line:match("^ *") * cw - self.sx
      local tx2 = x0 + math.max(chars(line, #line), #line:match("^ *") + 1) * cw - self.sx
      wavy(tx1, tx2, y + lh - 3, e.runtime and c.warning or c.danger)
      local note = (e.runtime and "▲ " or "● ") .. (e.title or "")
      lg.setFont(theme.fonts.small)
      local nx = math.max(tx2 + cw * 3, area.x + gutter + cw * 4)
      local nw = theme.fonts.small:getWidth(note) + 16
      lg.setColor(theme.alpha(e.runtime and c.warning or c.danger, 0.16))
      lg.rectangle("fill", nx, y + 3, nw, lh - 6, (lh - 6) / 2, (lh - 6) / 2)
      lg.setColor(e.runtime and c.warning or c.danger)
      lg.print(note, nx + 8, y + (lh - theme.fonts.small:getHeight()) / 2)
      if ui.mouse_in(rect.new(nx, y, nw, lh)) then
        self.hover_error = e
      end
    end
  end

  -- Carets.
  if focused then
    local on = (self.blink % 1.06) < 0.62
    for _, k in ipairs(b.carets) do
      if k.l >= first and k.l <= last and on then
        local cx, cy = self:xy_of(area, k.l, k.c)
        lg.setColor(c.accent)
        lg.rectangle("fill", math.floor(cx) - 1, cy + 3, 2, lh - 6)
      end
    end
  end

  -- Hovering a number shows a handle above it: drag it to change the number.
  self:draw_number_handle(area, hovered, mx, my)

  -- A scrollbar (just to show where you are; the wheel scrolls).
  local total = b:count() * lh + area.h * 0.5
  if total > area.h then
    local th = math.max(24, area.h * area.h / total)
    local tyy = area.y + (area.h - th) * (self.sy / math.max(1, total - area.h))
    ui.draw_rect(rect.new(area.x + area.w - 7, tyy, 4, th), theme.alpha(c.text, 0.16), 2)
    -- Error marks along the side.
    for ln in pairs(err_by_line) do
      lg.setColor(c.danger)
      lg.rectangle("fill", area.x + area.w - 8, area.y + (ln - 1) / math.max(1, b:count()) * area.h, 6, 3)
    end
  end
  ui.pop_clip()

  -- Popups: suggestions, the hint for the function you're in, hover help.
  if focused and self.complete then
    self:draw_complete(area)
  elseif focused and #b.carets == 1 then
    local k = b.carets[1]
    local sig = assist.signature(b.lines, k.l, k.c, self.cache.states[k.l])
    if sig then self:draw_signature(area, sig) end
  end
  self:draw_hover(area, hovered and not held, opts)
end

-- ---------------------------------------------------------- number drag ---

function Editor:start_scrub(l, a, text)
  self.scrub = { l = l, a = a, text = text, value = tonumber(text) or 0, x = ui.input.mx,
    decimals = #(text:match("%.(%d+)$") or "") }
  self.buf:break_undo()
  self.scrub_group = nil
end

-- While dragging: the number follows the mouse, a little at a time.
function Editor:update_scrub(mx)
  local sc = self.scrub
  if not sc then return end
  if not ui.input.down[1] then
    self.scrub = nil
    self.buf:break_undo()
    return
  end
  ui.set_cursor("sizewe")
  local b = self.buf
  local step = sc.decimals > 0 and 10 ^ -sc.decimals or 1
  local v = sc.value + math.floor((mx - sc.x) / 4) * step
  local s = sc.decimals > 0 and string.format("%." .. sc.decimals .. "f", v) or tostring(math.floor(v))
  local line = b:line(sc.l)
  if s == sc.text or line:sub(sc.a + 1, sc.a + #sc.text) ~= sc.text then return end
  b.carets = { { al = sc.l, ac = sc.a, l = sc.l, c = sc.a + #sc.text } }
  b:edit_all(function() return sc.l, sc.a, sc.l, sc.a + #sc.text, s end, "scrub")
  -- One drag is one step to undo.
  local u = b.undos[#b.undos]
  local g = self.scrub_group
  if g and u ~= g and b.undos[#b.undos - 1] == g then
    for _, e in ipairs(u.edits) do g.edits[#g.edits + 1] = e end
    g.after = u.after
    b.undos[#b.undos] = nil
  else
    self.scrub_group = u
  end
  b.carets = { { al = sc.l, ac = sc.a + #s, l = sc.l, c = sc.a + #s } }
  sc.text = s
  self.changed_by_key = true
end

function Editor:draw_number_handle(area, hovered, mx, my)
  local c = theme.colors
  local _, lh, cw = self:metrics()
  local h = self.handle
  -- Keep the handle while the mouse is on it.
  if h and not self.scrub and not (h.r and rect.contains(h.r, mx, my)) then h = nil end
  if not h and hovered and not self.scrub and not ui.input.down[1] then
    local l, col = self:pos_at(area, mx, my)
    local a, z, text = self:number_at(l, col)
    local x0 = self:text_origin(area)
    if a and mx >= x0 then
      local line = self.buf:line(l)
      local xa = x0 + chars(line, a) * cw - self.sx
      local xb = x0 + chars(line, z) * cw - self.sx
      local _, y = self:xy_of(area, l, a)
      if mx >= xa - 2 and mx <= xb + 2 then
        local w = math.max(xb - xa + 24, 40)
        local hh = math.floor(lh * 0.62)
        h = { l = l, a = a, text = text, r = rect.new(math.floor((xa + xb) / 2 - w / 2), y - hh + 2, w, hh) }
      end
    end
  end
  if self.scrub then
    local sc = self.scrub
    local line = self.buf:line(sc.l)
    local x0 = self:text_origin(area)
    local xa = x0 + chars(line, sc.a) * cw - self.sx
    local xb = xa + #sc.text * cw
    local _, y = self:xy_of(area, sc.l, sc.a)
    local w = math.max(xb - xa + 24, 40)
    local hh = math.floor(lh * 0.62)
    h = { l = sc.l, a = sc.a, text = sc.text, r = rect.new(math.floor((xa + xb) / 2 - w / 2), y - hh + 2, w, hh) }
  end
  self.handle = h
  if not h then return end
  ui.overlay(function()
    local r = h.r
    local hv, pressed = ui.interact("code:number-handle", r)
    if pressed then self:start_scrub(h.l, h.a, h.text) end
    local active = self.scrub ~= nil
    ui.draw_rect(r, active and c.sunflower or theme.alpha(c.sunflower, hv and 0.95 or 0.75), r.h / 2)
    ui.icon("chevron_left", r.x + 9, r.y + r.h / 2, r.h * 0.75, c.on_accent)
    ui.icon("chevron_right", r.x + r.w - 9, r.y + r.h / 2, r.h * 0.75, c.on_accent)
    if hv or active then ui.set_cursor("sizewe") end
    if hv and not active then ui.tooltip("Drag left or right to change this number", "code:number-handle") end
  end)
end

-- ------------------------------------------------------------- popups ---

local KIND_STYLE = {
  ["function"] = { "f", "sky" }, method = { "m", "sky" }, value = { "v", "teal" }, field = { "•", "lavender" },
  own = { "•", "lavender" }, event = { "e", "coral" }, keyword = { "k", "pink" }, word = { "w", "text_faint" },
  option = { "o", "peach" }, choice = { "\"", "mint" },
}

function Editor:draw_complete(area)
  local cpl = self.complete
  local c, m = theme.colors, theme.m
  local f = self:fonts()
  local _, lh, cw = self:metrics()
  local k = self.buf.carets[1]
  local cx, cy = self:xy_of(area, k.l, cpl.from)
  local visible = math.min(8, #cpl.items)
  local row = math.floor(lh * 0.95)
  local w = 0
  for i = 1, #cpl.items do
    local it = cpl.items[i]
    w = math.max(w, f:getWidth(it.label) + (it.detail and theme.fonts.small:getWidth(it.detail) + 24 or 0))
  end
  w = math.min(math.max(w + 48, 220), 460)
  local h = visible * row + 8
  local x = math.min(cx - 28, area.x + area.w - w - 4)
  local y = cy + lh
  if y + h > area.y + area.h and cy - h > area.y then y = cy - h end
  if cpl.index > cpl.scroll + visible then cpl.scroll = cpl.index - visible end
  if cpl.index <= cpl.scroll then cpl.scroll = cpl.index - 1 end
  ui.overlay(function()
    local box = rect.new(x, y, w, h)
    ui.draw_shadow(box, m.radius)
    ui.draw_rect(box, c.panel, m.radius)
    ui.draw_rect(box, c.border_strong, m.radius, "line", 1)
    ui.block(box, "complete-box")
    local typed = self.buf:line(k.l):sub(cpl.from + 1, k.c):lower()
    for i = cpl.scroll + 1, cpl.scroll + visible do
      local it = cpl.items[i]
      if not it then break end
      local rr = rect.new(x + 4, y + 4 + (i - cpl.scroll - 1) * row, w - 8, row)
      local hv, _, clicked = ui.interact("complete:" .. i, rr)
      if i == cpl.index then ui.draw_rect(rr, theme.alpha(c.accent, 0.22), 5)
      elseif hv then ui.draw_rect(rr, c.surface_hover, 5) end
      if clicked then
        cpl.index = i
        self:accept_complete()
        self.changed_by_key = true
        return
      end
      local style = KIND_STYLE[it.kind] or { "·", "text_faint" }
      local scol = c[style[2]] or c.text_faint
      local col = it.color and palette.resolve(it.color)
      if col then
        lg.setColor(col)
        lg.rectangle("fill", rr.x + 6, rr.y + rr.h / 2 - 6, 12, 12, 3, 3)
      else
        ui.draw_rect(rect.new(rr.x + 4, rr.y + rr.h / 2 - 8, 16, 16), theme.alpha(scol, 0.18), 4)
        ui.draw_text(style[1], rect.new(rr.x + 4, rr.y, 16, rr.h), theme.fonts.mono_small, scol, "center")
      end
      -- The typed letters stand out.
      lg.setFont(f)
      local tx = rr.x + 28
      local ty = rr.y + (rr.h - f:getHeight()) / 2
      local label = it.label
      local lower = label:lower()
      local start = lower:find(typed, 1, true)
      for j = 1, #label do
        local ch = label:sub(j, j)
        local hit = start and typed ~= "" and j >= start and j < start + #typed
        lg.setColor(hit and c.text or c.text_muted)
        lg.print(ch, tx, ty)
        tx = tx + f:getWidth(ch)
      end
      if it.detail then
        ui.draw_text(it.detail, rect.new(rr.x, rr.y, rr.w - 8, rr.h), theme.fonts.small, c.text_faint, "right")
      end
    end
    -- What the chosen one means.
    local it = cpl.items[cpl.index]
    if it and (it.about or it.example) then
      local dw = math.floor(300 * theme.zoom)
      local dx = x + w + 6
      if dx + dw > love.graphics.getWidth() - 8 then dx = x - dw - 6 end
      self:draw_doc_box(dx, y, dw, it.label, it.about, it.example, it.color)
    end
  end)
end

-- A small card: a title, a description and an example.
function Editor:draw_doc_box(x, y, w, title, about, example, color)
  local c, m = theme.colors, theme.m
  local body = theme.fonts.small
  local mono = theme.fonts.mono_small
  local pad = 12
  local _, about_lines = body:getWrap(about or "", w - pad * 2)
  local ex_lines = example and Buffer.split(example) or {}
  local h = pad * 2 + mono:getHeight() + 6 + #about_lines * body:getHeight() * 1.3
    + (#ex_lines > 0 and (#ex_lines * mono:getHeight() * 1.35 + 18) or 0)
  local box = rect.new(x, y, w, h)
  ui.draw_shadow(box, m.radius)
  ui.draw_rect(box, c.panel, m.radius)
  ui.draw_rect(box, c.border_strong, m.radius, "line", 1)
  local cy = y + pad
  local tx = x + pad
  local col = color and palette.resolve(color)
  if col then
    lg.setColor(col)
    lg.rectangle("fill", tx, cy + 1, 14, 14, 3, 3)
    tx = tx + 20
  end
  lg.setFont(theme.fonts.mono_bold)
  lg.setColor(c.sky)
  lg.print(title, tx, cy)
  cy = cy + mono:getHeight() + 6
  lg.setFont(body)
  lg.setColor(c.text_muted)
  for _, line in ipairs(about_lines) do
    lg.print(line, x + pad, cy)
    cy = cy + body:getHeight() * 1.3
  end
  if #ex_lines > 0 then
    cy = cy + 6
    local exh = #ex_lines * mono:getHeight() * 1.35 + 8
    ui.draw_rect(rect.new(x + pad - 4, cy - 4, w - pad * 2 + 8, exh), c.surface, 5)
    lg.setFont(mono)
    for _, line in ipairs(ex_lines) do
      local toks = lex.line(line, "")
      local kinds = classify(line, toks)
      local colors = token_colors()
      for i, t in ipairs(toks) do
        if t[1] ~= "space" then
          lg.setColor(colors[kinds[i] or t[1]] or c.text)
          lg.print(line:sub(t[2], t[3]), x + pad + (t[2] - 1) * mono:getWidth("M"), cy)
        end
      end
      cy = cy + mono:getHeight() * 1.35
    end
  end
end

function Editor:draw_signature(area, sig)
  local c, m = theme.colors, theme.m
  local f = theme.fonts.mono_small
  local fb = theme.fonts.mono_bold
  local _, lh = self:metrics()
  local k = self.buf.carets[1]
  local cx, cy = self:xy_of(area, k.l, k.c)
  local parts = { sig.name .. "(" }
  for i, p in ipairs(sig.params) do
    parts[#parts + 1] = { p, i == sig.active }
    if i < #sig.params then parts[#parts + 1] = ", " end
  end
  parts[#parts + 1] = ")"
  local w = 0
  for _, p in ipairs(parts) do
    if type(p) == "string" then w = w + f:getWidth(p) else w = w + (p[2] and fb or f):getWidth(p[1]) end
  end
  local about = sig.extra or sig.about or ""
  local _, lines = theme.fonts.small:getWrap(about, math.max(w, 260 * theme.zoom))
  lines = { lines[1], lines[2] }
  local bw = math.max(w, 260 * theme.zoom) + 24
  local bh = f:getHeight() + 16 + #lines * theme.fonts.small:getHeight() * 1.25
  local x = math.max(area.x + 4, math.min(cx - 30, area.x + area.w - bw - 4))
  local y = cy - bh - 4
  if y < area.y then y = cy + lh + 4 end
  ui.overlay(function()
    local box = rect.new(x, y, bw, bh)
    ui.draw_shadow(box, m.radius)
    ui.draw_rect(box, c.panel, m.radius)
    ui.draw_rect(box, c.border_strong, m.radius, "line", 1)
    local tx = x + 12
    for _, p in ipairs(parts) do
      if type(p) == "string" then
        lg.setFont(f)
        lg.setColor(c.text_muted)
        lg.print(p, tx, y + 8)
        tx = tx + f:getWidth(p)
      else
        lg.setFont(p[2] and fb or f)
        lg.setColor(p[2] and c.sunflower or c.text_muted)
        lg.print(p[1], tx, y + 8)
        if p[2] then lg.rectangle("fill", tx, y + 8 + f:getHeight() + 1, fb:getWidth(p[1]), 1.5) end
        tx = tx + (p[2] and fb or f):getWidth(p[1])
      end
    end
    lg.setFont(theme.fonts.small)
    lg.setColor(c.text_faint)
    for i, line in ipairs(lines) do
      lg.print(line, x + 12, y + 12 + f:getHeight() + (i - 1) * theme.fonts.small:getHeight() * 1.25)
    end
  end)
end

-- Rest the mouse on a word to see what it means.
function Editor:draw_hover(area, hovering, opts)
  local h = self.hover
  local mx, my = ui.input.mx, ui.input.my
  local err = self.hover_error
  self.hover_error = nil
  if not hovering or self.complete then h.t = 0 h.at = nil return end
  if h.x ~= mx or h.y ~= my then h.t, h.x, h.y = 0, mx, my return end
  h.t = h.t + ui.dt
  if h.t < 0.55 then return end
  local c = theme.colors
  if err then
    local dw = math.floor(340 * theme.zoom)
    ui.overlay(function()
      self:draw_doc_box(math.min(mx, love.graphics.getWidth() - dw - 8), my + 18, dw,
        err.title or "A mistake", (err.text or "") .. (err.runtime and "  (This happened while the game was running.)" or ""))
    end)
    return
  end
  local l, col = self:pos_at(area, mx, my)
  local x0 = self:text_origin(area)
  if mx < x0 then return end
  local num = self:number_at(l, col)
  if num and love.keyboard.isDown("lalt", "ralt") then return end
  local info = assist.hover(self.buf.lines, l, col, self.cache.states[l])
  if num and not info then
    info = { name = "A number", about = "Drag the little handle above it left or right to change it. The game updates as you drag." }
  end
  if not info then return end
  local dw = math.floor(320 * theme.zoom)
  ui.overlay(function()
    self:draw_doc_box(math.min(mx, love.graphics.getWidth() - dw - 8), my + 18, dw, info.name, info.about, info.example, info.color)
  end)
end

-- ------------------------------------------------------------- find bar ---

function Editor:draw_find(r, opts)
  local c, m = theme.colors, theme.m
  local fs = self.find
  ui.draw_rect(r, c.panel_header, m.radius)
  local inner = rect.inset(r, 6, 6)
  local row1 = rect.cut_top(inner, m.row)
  rect.cut_top(inner, 6)
  local toggle = rect.cut_left(row1, m.row)
  if ui.icon_button(fs.show_replace and "chevron_down" or "chevron_right", { rect = toggle, id = "find:toggle",
    tooltip = fs.show_replace and "Hide replace" or "Replace too (Ctrl+H)" }) then
    fs.show_replace = not fs.show_replace
  end
  rect.cut_left(row1, 4)
  local close = rect.cut_right(row1, m.row)
  if ui.icon_button("close", { rect = close, id = "find:close", tooltip = "Close (Esc)" }) then
    fs.open = false
    ui.set_focus(self.id)
  end
  local nav = rect.cut_right(row1, m.row * 2 + 4)
  local count_r = rect.cut_right(row1, 84 * theme.zoom)
  local word_r = rect.cut_right(row1, m.row)
  local case_r = rect.cut_right(row1, m.row)
  rect.cut_right(row1, 4)
  local qid = ui.id("find:query")
  if fs.focus_query then
    ui.set_focus(qid)
    fs.focus_query = false
  end
  -- Esc in the box closes the bar (checked before the box uses up the key).
  local rid = ui.id("find:replace")
  if ui.focus == qid or ui.focus == rid then
    for _, ev in ipairs(ui.input.keys) do
      if ev.key == "escape" then
        fs.open = false
        self.focus_after_find = true
      end
    end
  end
  local q, changed, submitted = ui.text_input("find:query", fs.query, { rect = row1, placeholder = "Find", max_len = 200 })
  if changed then
    fs.query = q
    -- Jump to the first match as you type.
    local list = self:matches()
    if #list > 0 then
      local k = self.buf.carets[1]
      local l1, c1 = self.buf:selection(k)
      self.buf:set_caret(l1, c1)
      self:find_next(1)
    else
      fs.index = 0
    end
  end
  if submitted then self:find_next(love.keyboard.isDown("lshift", "rshift") and -1 or 1) end
  if ui.button("Aa", { rect = case_r, id = "find:case", variant = fs.case and "primary" or "ghost", color = c.lavender,
    tooltip = "Match upper and lower case" }) then fs.case = not fs.case end
  if ui.button("W", { rect = word_r, id = "find:word", variant = fs.word and "primary" or "ghost", color = c.lavender,
    tooltip = "Whole words only" }) then fs.word = not fs.word end
  local list = self:matches()
  local label = fs.query == "" and "" or (#list == 0 and "No matches" or ((fs.index > 0 and fs.index or "?") .. " of " .. #list))
  ui.draw_text(label, count_r, theme.fonts.small, #list == 0 and fs.query ~= "" and c.danger or c.text_muted, "center")
  local nb = rect.columns(nav, { 1, 1 }, 4)
  if ui.icon_button("chevron_left", { rect = nb[1], id = "find:prev", tooltip = "Previous (Shift+Enter)" }) then self:find_next(-1) end
  if ui.icon_button("chevron_right", { rect = nb[2], id = "find:next", tooltip = "Next (Enter)" }) then self:find_next(1) end

  if fs.show_replace then
    local row2 = rect.cut_top(inner, m.row)
    rect.cut_left(row2, m.row + 4)
    local all = rect.cut_right(row2, 112 * theme.zoom)
    rect.cut_right(row2, 4)
    local one = rect.cut_right(row2, 90 * theme.zoom)
    rect.cut_right(row2, 4)
    local rtext = ui.text_input("find:replace", fs.replace, { rect = row2, placeholder = "Replace with", max_len = 200 })
    fs.replace = rtext
    if ui.button("Replace", { rect = one, id = "find:one", disabled = #list == 0, tooltip = "Replace this one and go to the next" }) then
      local k = self.buf.carets[1]
      local sel = self.buf:get(self.buf:selection(k))
      local same = fs.case and sel == fs.query or sel:lower() == fs.query:lower()
      if same and self.buf:has_selection(k) then self.buf:insert(fs.replace, "replace") end
      self:find_next(1)
      self.changed_by_key = true
    end
    if ui.button("Replace all", { rect = all, id = "find:all", variant = "primary", color = c.lavender, disabled = #list == 0 }) then
      local n = self.buf:replace_all(fs.query, fs.replace, { case = fs.case, word = fs.word })
      self.changed_by_key = true
      if opts.on_toast then opts.on_toast("Replaced " .. n .. (n == 1 and " match" or " matches")) end
    end
  end
end

-- --------------------------------------------------------------- helpers ---

function Editor:focus() ui.set_focus(self.id or ui.id("editor")) end

function Editor:goto_line(l)
  l = math.max(1, math.min(self.buf:count(), l))
  local ind = #self.buf:indent_of(l)
  self.buf:set_caret(l, ind)
  self.want_visible = true
  -- Put it a little way down from the top, so it's easy to see.
  local _, lh = self:metrics()
  self.ty = math.max(0, (l - 6) * lh)
end

return editor
