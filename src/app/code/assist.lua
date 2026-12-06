-- The Code page's helper: what to suggest while typing, the hint for the
-- function you're inside, and what a word means. No drawing here.
local lex = require("core.lualex")
local docs = require("engine.docs")

local assist = {}

local KIND_RANK = { event = 1, option = 1, choice = 1, field = 2, own = 2, ["function"] = 3, method = 3,
  value = 3, word = 4, keyword = 5 }

local KEYWORD_LIST = { "if", "then", "else", "elseif", "end", "for", "in", "do", "while", "repeat", "until",
  "function", "local", "return", "and", "or", "not", "true", "false", "nil", "break" }

-- How well `prefix` matches `label` (bigger is better), or nil.
function assist.score(prefix, label)
  if prefix == "" then return 1 end
  local p, l = prefix:lower(), label:lower()
  if l:sub(1, #p) == p then return 1000 - #l + (label:sub(1, #prefix) == prefix and 5 or 0) end
  local at = l:find(p, 1, true)
  if at then return 600 - at end
  -- Letters in order, with extra credit for the starts of words: "dt" → "distance_to".
  local i, s, prev = 1, 300, 0
  for j = 1, #l do
    if l:sub(j, j) == p:sub(i, i) then
      if j == 1 or l:sub(j - 1, j - 1) == "_" then s = s + 10 end
      s = s - (j - prev - 1)
      prev = j
      i = i + 1
      if i > #p then return s end
    end
  end
  return nil
end

local function sorted(items, prefix)
  local out = {}
  local seen = {}
  for _, it in ipairs(items) do
    if not seen[it.label] then
      local sc = assist.score(prefix, it.match or it.label)
      if sc then
        it.score = sc
        out[#out + 1] = it
        seen[it.label] = true
      end
    end
  end
  table.sort(out, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    local ra, rb = KIND_RANK[a.kind] or 9, KIND_RANK[b.kind] or 9
    if ra ~= rb then return ra < rb end
    return a.label < b.label
  end)
  return out
end

local function significant(toks, line)
  local out = {}
  for _, t in ipairs(toks) do
    if t[1] ~= "space" then out[#out + 1] = { kind = t[1], a = t[2], b = t[3], text = line:sub(t[2], t[3]) } end
  end
  return out
end

-- The call or table that position `upto` (in the list of tokens) is inside:
-- { open = "(" or "{", name = function name, arg = argument number, index = token index }
local function enclosing(toks, upto)
  local depth, commas = 0, 0
  for i = upto, 1, -1 do
    local t = toks[i]
    if t.kind == "op" then
      if t.text == ")" or t.text == "}" or t.text == "]" then depth = depth + 1
      elseif t.text == "(" or t.text == "{" or t.text == "[" then
        if depth == 0 then
          local name
          local p = toks[i - 1]
          if t.text == "(" and p and p.kind == "name" then name = p.text end
          return { open = t.text, name = name, arg = commas + 1, index = i }
        end
        depth = depth - 1
      elseif t.text == "," and depth == 0 then
        commas = commas + 1
      end
    end
  end
end
assist.enclosing = enclosing

-- The first argument of a call, if it's a plain string: use("platformer", {...}) → "platformer".
local function first_string_arg(toks, open_index)
  local t = toks[open_index + 1]
  if t and t.kind == "string" then return t.text:sub(2, -2) end
end

local function choice_items(kind, ctx)
  local list = {}
  if kind == "object" then
    for _, n in ipairs(ctx.objects or {}) do
      if n ~= "Game" and n ~= "Tests" then list[#list + 1] = { label = n, insert = n, kind = "choice", detail = "object" } end
    end
  elseif kind == "sprite" or kind == "anim" or kind == "map" or kind == "song" then
    local from = ({ sprite = ctx.sprites, anim = ctx.anims, map = ctx.maps, song = ctx.songs })[kind]
    for _, n in ipairs(from or {}) do
      list[#list + 1] = { label = n, insert = n, kind = "choice", detail = kind == "anim" and "animation" or kind }
    end
  else
    if kind == "sound" then
      for _, n in ipairs(ctx.effects or {}) do
        list[#list + 1] = { label = n, insert = n, kind = "choice", detail = "your sound" }
      end
    end
    for _, n in ipairs(docs.CHOICES[kind] or {}) do
      list[#list + 1] = { label = n, insert = n, kind = "choice", detail = kind, about = docs.choice_about(kind, n),
        color = kind == "color" and n or nil }
    end
  end
  return list
end

local function member_items(base, ctx)
  local list = {}
  if base == "game" then
    for k, about in pairs(docs.GAME_FIELDS) do list[#list + 1] = { label = k, insert = k, kind = "field", about = about } end
    for _, k in ipairs(ctx.game_fields or {}) do
      list[#list + 1] = { label = k, insert = k, kind = "own", detail = "the Game's value" }
    end
  elseif base == "math" or base == "string" or base == "table" then
    local lib = ({ math = math, string = string, table = table })[base]
    for k, v in pairs(lib) do
      list[#list + 1] = { label = k, insert = k, kind = type(v) == "function" and "function" or "value", detail = base }
    end
  elseif base == "mouse" then
    for _, k in ipairs({ "x", "y", "down", "pressed", "released" }) do
      list[#list + 1] = { label = k, insert = k, kind = "field", about = "Part of the mouse: " .. k }
    end
  elseif base == "camera" then
    for _, k in ipairs({ "x", "y" }) do list[#list + 1] = { label = k, insert = k, kind = "field" } end
  else
    for _, k in ipairs(docs.METHODS) do
      local it = docs.items[k]
      list[#list + 1] = { label = k, insert = k, kind = "method", detail = docs.signature(k), about = it and it.about }
    end
    for _, k in ipairs(docs.FIELD_ORDER) do
      local it = docs.items[k]
      list[#list + 1] = { label = k, insert = k, kind = "field", about = it and it.about }
    end
  end
  return list
end

-- Every word in the text, for "words from this file" suggestions.
function assist.words(text, skip)
  local seen, out = {}, {}
  for w in text:gmatch("[%a_][%w_]*") do
    if #w > 2 and not seen[w] and not lex.KEYWORDS[w] and not lex.CONSTANTS[w] and not docs.items[w] then
      seen[w] = true
      out[#out + 1] = w
    end
  end
  if skip then
    -- The word being typed only counts if it's also somewhere else.
    local n = 0
    for _ in text:gmatch("%f[%w_]" .. skip:gsub("%p", "%%%0") .. "%f[^%w_]") do n = n + 1 end
    if n <= 1 then
      for i, w in ipairs(out) do if w == skip then table.remove(out, i) break end end
    end
  end
  return out
end

-- Values the Game has, from every object's code: game.score, lives = 3 in Game...
function assist.game_fields(sources)
  local seen, out = {}, {}
  local function add(k)
    if not seen[k] and not docs.GAME_FIELDS[k] and not lex.KEYWORDS[k] then seen[k] = true out[#out + 1] = k end
  end
  for _, s in ipairs(sources or {}) do
    for k in s.text:gmatch("game%.([%a_][%w_]*)") do add(k) end
    if s.name == "Game" then
      for line in (s.text .. "\n"):gmatch("([^\n]*)\n") do
        if not line:match("^%s*local%s") and not line:match("^%s*%-%-") then
          local k = line:match("^%s*([%a_][%w_]*)%s*=[^=]")
          if k then add(k) end
        end
      end
    end
  end
  table.sort(out)
  return out
end

-- Suggestions at (l, c). ctx: { objects, game_fields, state (line start state), events_used }
-- Returns { items, from, to, kind } or nil. from/to: the columns the
-- chosen item replaces.
function assist.complete(lines, l, c, ctx, forced)
  ctx = ctx or {}
  local line = lines[l] or ""
  local head = line:sub(1, c)
  local raw = lex.line(head, ctx.state or "")
  local last_raw = raw[#raw]
  if ctx.state and ctx.state ~= "" and #raw == 1 and last_raw[1] ~= "name" then return nil end
  local toks = significant(raw, head)
  local last = toks[#toks]
  local ends_in_space = last_raw and last_raw[1] == "space"

  if last and last.kind == "comment" then return nil end

  -- Inside quotes: names of objects, abilities, sounds, colours...
  if last and last.kind == "unfinished" then
    local content = head:sub(last.a + 1)
    local kind
    local prev = toks[#toks - 1]
    if prev and prev.kind == "op" and prev.text == "=" then
      local name = toks[#toks - 2]
      kind = name and docs.STRING_FIELDS[name.text]
    else
      local e = enclosing(toks, #toks - 1)
      if e and e.open == "(" and e.name and docs.STRING_ARGS[e.name] then
        kind = docs.STRING_ARGS[e.name][e.arg]
      end
    end
    if not kind then return nil end
    local items = sorted(choice_items(kind, ctx), content)
    if #items == 0 then return nil end
    if #items == 1 and items[1].insert == content and not forced then return nil end
    return { items = items, from = last.a, to = c, kind = "string", what = kind }
  end
  if last and (last.kind == "string" or last.kind == "number") and not forced then return nil end

  local prefix, from = "", c
  local word = last and (last.kind == "name" or last.kind == "keyword" or last.kind == "constant") and not ends_in_space and last
  if word then prefix, from = word.text, word.a - 1 end
  local before_i = word and #toks - 1 or #toks
  local before = toks[before_i]

  -- After a dot: game.score, other.destroy...
  if before and before.kind == "op" and (before.text == "." or before.text == ":") then
    local base = toks[before_i - 1]
    if not base or base.kind ~= "name" then return nil end
    local items = sorted(member_items(base.text, ctx), prefix)
    if #items == 0 then return nil end
    return { items = items, from = from, to = c, kind = "member" }
  end

  -- Inside use("ability", { ... }): that ability's options.
  local e = enclosing(toks, before_i)
  if e and e.open == "{" then
    local outer = enclosing(toks, e.index - 1)
    if outer and outer.name == "use" and outer.arg == 2 and (before.text == "{" or before.text == ",") then
      local ability = first_string_arg(toks, outer.index)
      local list = {}
      for _, o in ipairs(docs.ability_options(ability)) do
        list[#list + 1] = { label = o.name, insert = o.name .. " = ", kind = "option",
          detail = "default " .. tostring(o.default), about = o.about }
      end
      local items = sorted(list, prefix)
      if #items > 0 then return { items = items, from = from, to = c, kind = "option" } end
    end
  end

  if not word and not forced then return nil end
  if word and word.kind ~= "name" and not forced then return nil end

  -- After "function ": the events, with their brackets.
  if before and before.kind == "keyword" and before.text == "function" then
    local list = {}
    for _, ev in ipairs(docs.EVENTS) do
      local it = docs.items[ev]
      list[#list + 1] = { label = docs.signature(ev), match = ev, insert = docs.signature(ev), kind = "event",
        about = it.about, example = it.example }
    end
    local items = sorted(list, prefix)
    if #items == 0 then return nil end
    return { items = items, from = from, to = c, kind = "name" }
  end

  local list = {}
  -- At the start of a line, a whole event: "upd" → function update(dt) ... end
  local at_start = head:sub(1, from):match("^%s*$") ~= nil
  if at_start then
    local ind = head:match("^%s*")
    for _, ev in ipairs(docs.EVENTS) do
      if not (ctx.events_used and ctx.events_used[ev]) then
        local it = docs.items[ev]
        local sig = docs.signature(ev)
        local insert = "function " .. sig .. "\n" .. ind .. "  \n" .. ind .. "end"
        list[#list + 1] = { label = "function " .. sig, match = ev, insert = insert,
          caret_at = #("function " .. sig .. "\n" .. ind .. "  "), kind = "event",
          detail = "event", about = it.about, example = it.example }
      end
    end
  end
  for name, it in pairs(docs.items) do
    if it.kind ~= "event" then
      list[#list + 1] = { label = name, insert = name, kind = it.kind,
        detail = it.params and docs.signature(name) or nil, about = it.about, example = it.example }
    end
  end
  for _, k in ipairs(KEYWORD_LIST) do list[#list + 1] = { label = k, insert = k, kind = "keyword" } end
  for _, w in ipairs(assist.words(table.concat(lines, "\n"), prefix)) do
    list[#list + 1] = { label = w, insert = w, kind = "word", detail = "in this file" }
  end
  local items = sorted(list, prefix)
  -- Don't offer what's already typed in full.
  if #items > 0 and items[1].insert == prefix and not forced then
    if #items == 1 or (items[2] and assist.score(prefix, items[2].match or items[2].label) < 900) then return nil end
  end
  if #items == 0 then return nil end
  return { items = items, from = from, to = c, kind = "name" }
end

-- The function call the caret is inside: { name, params, active, about } or nil.
function assist.signature(lines, l, c, state)
  local head = (lines[l] or ""):sub(1, c)
  local toks = significant(lex.line(head, state or ""), head)
  local last = toks[#toks]
  if last and (last.kind == "comment") then return nil end
  local e = enclosing(toks, #toks)
  if not e or e.open ~= "(" or not e.name then return nil end
  local it = docs.items[e.name]
  if not it or not it.params or #it.params == 0 then return nil end
  local info = { name = e.name, params = it.params, active = math.min(e.arg, #it.params), about = it.about }
  -- use("platformer", ...: the ability's own description too.
  if e.name == "use" then
    local ability = first_string_arg(toks, e.index)
    local a = ability and require("engine.abilities")[ability]
    if type(a) == "table" and a.about then info.extra = ability .. ": " .. a.about end
  end
  return info
end

-- What the word at column c means: a docs item, or a choice inside quotes.
function assist.hover(lines, l, c, state)
  local line = lines[l] or ""
  local toks = significant(lex.line(line, state or ""), line)
  for i, t in ipairs(toks) do
    if c >= t.a - 1 and c < t.b then
      if t.kind == "name" then
        local prev = toks[i - 1]
        local after_dot = prev and prev.kind == "op" and (prev.text == "." or prev.text == ":")
        local base = after_dot and toks[i - 2] and toks[i - 2].text
        if base == "game" and docs.GAME_FIELDS[t.text] then
          return { name = "game." .. t.text, about = docs.GAME_FIELDS[t.text], kind = "field" }
        end
        if after_dot and base ~= "game" and not docs.items[t.text] then return nil end
        if after_dot and base == "game" then return { name = "game." .. t.text, about = "One of the Game's own values.", kind = "own" } end
        local it = docs.items[t.text]
        if it then
          return { name = it.params and docs.signature(t.text) or t.text, about = it.about, example = it.example, kind = it.kind }
        end
        return nil
      elseif t.kind == "string" then
        local content = t.text:sub(2, -2)
        local e = enclosing(toks, i - 1)
        local prev = toks[i - 1]
        local kind
        if prev and prev.text == "=" and toks[i - 2] then kind = docs.STRING_FIELDS[toks[i - 2].text]
        elseif e and e.open == "(" and e.name and docs.STRING_ARGS[e.name] then kind = docs.STRING_ARGS[e.name][e.arg] end
        if kind and kind ~= "object" then
          local about = docs.choice_about(kind, content)
          if about then return { name = "\"" .. content .. "\"", about = about, kind = kind, color = kind == "color" and content or nil } end
        end
        return nil
      end
      return nil
    end
  end
end

-- The functions in a file, for the list beside the code: { name, line, event }.
function assist.outline(lines)
  local out = {}
  for l, s in ipairs(lines) do
    local name, params = s:match("^%s*function%s+([%w_%.:]+)%s*%(([^)]*)%)?")
    if not name then name, params = s:match("^%s*local%s+function%s+([%w_]+)%s*%(([^)]*)%)?") end
    local test_name = not name and s:match("^%s*test%s*%(%s*[\"'](.-)[\"']")
    if test_name then out[#out + 1] = { name = "test", params = "\"" .. test_name .. "\"", line = l, event = true } end
    if name then
      local ev = false
      for _, e in ipairs(docs.EVENTS) do if e == name then ev = true end end
      out[#out + 1] = { name = name, params = params or "", line = l, event = ev }
    end
  end
  return out
end

return assist
