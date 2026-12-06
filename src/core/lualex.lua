-- Splits a line of Lua into tokens, for colouring and for working out
-- what the person is typing. Works one line at a time: `state` says
-- whether the line starts inside a long comment or string ("c0", "s1"...).
local lex = {}

local function set(list)
  local t = {}
  for w in list:gmatch("%S+") do t[w] = true end
  return t
end

lex.KEYWORDS = set("and break do else elseif end for function goto if in local not or repeat return then until while")
lex.CONSTANTS = set("true false nil")

-- Tokens: { kind, first, last } with byte positions in the line.
-- kinds: space comment string unfinished number keyword constant name op
function lex.line(s, state)
  local toks = {}
  local n = #s
  local i = 1
  local function add(kind, a, b) toks[#toks + 1] = { kind, a, b } end
  state = state or ""
  if state ~= "" then
    local kind = state:sub(1, 1) == "c" and "comment" or "string"
    local close = "]" .. ("="):rep(tonumber(state:sub(2)) or 0) .. "]"
    local _, b = s:find(close, 1, true)
    if not b then
      if n > 0 then add(kind, 1, n) end
      return toks, state
    end
    add(kind, 1, b)
    i = b + 1
  end
  while i <= n do
    local ch = s:sub(i, i)
    local byte = s:byte(i)
    if ch == " " or ch == "\t" then
      local e = s:find("[^ \t]", i) or n + 1
      add("space", i, e - 1)
      i = e
    elseif ch == "-" and s:sub(i + 1, i + 1) == "-" then
      local lvl = s:match("^%[(=*)%[", i + 2)
      if lvl then
        local _, b = s:find("]" .. lvl .. "]", i + 4 + #lvl, true)
        if not b then
          add("comment", i, n)
          return toks, "c" .. #lvl
        end
        add("comment", i, b)
        i = b + 1
      else
        add("comment", i, n)
        i = n + 1
      end
    elseif ch == "\"" or ch == "'" then
      local j = i + 1
      while j <= n do
        local c = s:sub(j, j)
        if c == "\\" then j = j + 2
        elseif c == ch then break
        else j = j + 1 end
      end
      if j > n then
        add("unfinished", i, n)
        i = n + 1
      else
        add("string", i, j)
        i = j + 1
      end
    elseif ch == "[" and s:match("^%[=*%[", i) then
      local lvl = s:match("^%[(=*)%[", i)
      local _, b = s:find("]" .. lvl .. "]", i + 2 + #lvl, true)
      if not b then
        add("string", i, n)
        return toks, "s" .. #lvl
      end
      add("string", i, b)
      i = b + 1
    elseif ch:match("%d") or (ch == "." and s:sub(i + 1, i + 1):match("%d")) then
      local _, b = s:find("^0[xX]%x*", i)
      if not b then _, b = s:find("^%d*%.?%d*[eE][%+%-]?%d+", i) end
      if not b then _, b = s:find("^%d*%.?%d*", i) end
      add("number", i, b)
      i = b + 1
    elseif ch:match("[%a_]") or byte >= 128 then
      local a, b = s:find("^[%w_\128-\255]+", i)
      local w = s:sub(a, b)
      add(lex.KEYWORDS[w] and "keyword" or (lex.CONSTANTS[w] and "constant" or "name"), a, b)
      i = b + 1
    else
      local three, two = s:sub(i, i + 2), s:sub(i, i + 1)
      local len = 1
      if three == "..." then len = 3
      elseif two == "==" or two == "~=" or two == "<=" or two == ">=" or two == ".." or two == "::" then len = 2 end
      add("op", i, i + len - 1)
      i = i + len
    end
  end
  return toks, ""
end

-- The text of token t in line s.
function lex.text(s, t) return s:sub(t[2], t[3]) end

-- Tokens for all of `lines`, only redoing lines that changed (or whose
-- starting state changed). cache comes from lex.new_cache().
function lex.update(cache, lines)
  local states, tokens, seen, in_state = cache.states, cache.tokens, cache.lines, cache.in_state
  states[1] = ""
  for l = 1, #lines do
    local s = lines[l]
    local state_in = states[l] or ""
    if not (seen[l] == s and in_state[l] == state_in and tokens[l]) then
      local toks, out = lex.line(s, state_in)
      tokens[l], seen[l], in_state[l] = toks, s, state_in
      states[l + 1] = out
    end
  end
  for l = #lines + 1, #seen do tokens[l], seen[l], in_state[l] = nil, nil, nil end
end

function lex.new_cache() return { states = { "" }, tokens = {}, lines = {}, in_state = {} } end

return lex
