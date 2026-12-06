-- Turns Lua's error messages into plain words, with a "did you mean"
-- when a name looks like a typo.
local sandbox = require("engine.sandbox")

local errors = {}

-- How many small edits turn a into b (swapping two letters counts as one).
function errors.distance(a, b)
  a, b = a:lower(), b:lower()
  local la, lb = #a, #b
  if math.abs(la - lb) > 3 then return 99 end
  local d = {}
  for i = 0, la do d[i] = { [0] = i } end
  for j = 0, lb do d[0][j] = j end
  for i = 1, la do
    for j = 1, lb do
      local cost = a:byte(i) == b:byte(j) and 0 or 1
      local v = math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
      if i > 1 and j > 1 and a:byte(i) == b:byte(j - 1) and a:byte(i - 1) == b:byte(j) then
        v = math.min(v, d[i - 2][j - 2] + 1)
      end
      d[i][j] = v
    end
  end
  return d[la][lb]
end

-- The closest known name to `name`, if it's close enough to be a typo.
function errors.suggest(name, known)
  local best, best_d = nil, 99
  local limit = #name <= 4 and 1 or 2
  for _, k in ipairs(known or {}) do
    if k ~= name then
      local d = errors.distance(name, k)
      if d < best_d or (d == best_d and best and #k < #best) then best, best_d = k, d end
    end
  end
  if best_d <= limit then return best end
end

local function did_you_mean(name, known)
  local s = errors.suggest(name, known)
  return s and (" Did you mean `" .. s .. "`?") or ""
end

local KIND = {
  ["perform arithmetic on"] = "do maths with",
  ["concatenate"] = "join text with",
  ["index"] = "look inside",
  ["call"] = "use",
  ["compare"] = "compare",
}

-- Each rule: a pattern for Lua's message → a function returning title, text.
local rules = {
  { "^" .. sandbox.TOO_LONG, function()
    return "This took too long",
      "The game stopped because something kept going for over a second. " ..
      "Look for a `while` or `repeat` loop that never finishes."
  end },

  -- Runtime: a name that doesn't exist.
  { "^attempt to call global '([%w_]+)' %(a nil value%)", function(name, known)
    return "`" .. name .. "` isn't something you can use here",
      "There's no ability or function called `" .. name .. "`." .. did_you_mean(name, known)
  end },
  { "^attempt to call field '([%w_]+)' %(a nil value%)", function(name, known)
    return "`" .. name .. "` isn't something you can use here",
      "The thing before the dot doesn't have `" .. name .. "`." .. did_you_mean(name, known)
  end },
  { "^attempt to call method '([%w_]+)' %(a nil value%)", function(name, known)
    return "`" .. name .. "` isn't something you can use here",
      "The thing before the `:` doesn't have `" .. name .. "`." .. did_you_mean(name, known) ..
      " In LuNooka you usually write a dot: `other." .. name .. "()`."
  end },
  { "^attempt to (.-) global '([%w_]+)' %(a nil value%)", function(what, name, known)
    return "`" .. name .. "` doesn't have a value yet",
      "You tried to " .. (KIND[what] or what) .. " `" .. name .. "`, but it's empty (nil)." ..
      did_you_mean(name, known) .. " If it's new, give it a starting value in `create()`."
  end },
  { "^attempt to (.-) field '([%w_]+)' %(a nil value%)", function(what, name, known)
    return "`" .. name .. "` doesn't have a value yet",
      "You tried to " .. (KIND[what] or what) .. " `" .. name .. "`, but it's empty (nil)." ..
      did_you_mean(name, known)
  end },
  { "^attempt to (.-) %a+ '([%w_]+)' %(a nil value%)", function(what, name)
    return "`" .. name .. "` is empty",
      "You tried to " .. (KIND[what] or what) .. " `" .. name .. "`, but it's nil. " ..
      "Check it's set before this line, or use `if " .. name .. " then` first."
  end },
  { "^attempt to (.-) a nil value", function(what)
    return "Something here is empty",
      "You tried to " .. (KIND[what] or what) .. " something that's nil (has no value). " ..
      "Check the names on this line are spelled right and have values."
  end },
  { "^attempt to compare (%a+) with (%a+)", function(a, b)
    return "Can't compare those",
      "This line compares a " .. a .. " with a " .. b .. " (like `<` or `>`). Both sides need to be numbers, " ..
      "or both text. One of them may not have a value yet."
  end },
  { "^attempt to perform arithmetic on (.-) '([%w_]+)' %(a (%a+) value%)", function(_, name, kind)
    return "Can't do maths with `" .. name .. "`",
      "`" .. name .. "` is " .. (kind == "string" and "text" or ("a " .. kind)) .. ", not a number."
  end },
  { "^attempt to concatenate (.-) '([%w_]+)' %(a (%a+) value%)", function(_, name, kind)
    return "Can't join `" .. name .. "` to text",
      "`..` joins text, but `" .. name .. "` is a " .. kind .. ". Wrap it like this: `tostring(" .. name .. ")`."
  end },
  { "^stack overflow", function()
    return "A function keeps calling itself",
      "Something here calls itself over and over without stopping. Make sure it has a way to finish."
  end },

  -- Typing mistakes (the code can't be read at all).
  { "^'end' expected %(to close '(%a+)' at line (%d+)%)", function(what, line)
    return "Missing an `end`",
      "The `" .. what .. "` on line " .. line .. " needs an `end` to finish it."
  end },
  { "^'end' expected", function()
    return "Missing an `end`",
      "Every `function`, `if`, `for` and `while` needs its own `end`."
  end },
  { "^'then' expected", function()
    return "Missing `then`", "An `if` needs `then` after its check: `if score > 10 then`."
  end },
  { "^'do' expected", function()
    return "Missing `do`", "A `for` or `while` needs `do` after it: `for i = 1, 10 do`."
  end },
  { "^'%)' expected", function()
    return "Missing a `)`", "A bracket was opened with `(` but never closed."
  end },
  { "^'}' expected", function()
    return "Missing a `}`", "A list or table was opened with `{` but never closed."
  end },
  { "^'=' expected near '(.-)'", function(near)
    return "This line doesn't make sense yet",
      "LuNooka expected an `=` before `" .. near .. "`. Is a word misspelled, or missing a `(`?"
  end },
  { "^unfinished string", function()
    return "Text that never ends", "Some text starts with a quote mark but doesn't have one at the end."
  end },
  { "^unexpected symbol near '(.-)'", function(near)
    return "Something unexpected", "LuNooka didn't expect `" .. near .. "` here. Check this line for a typo."
  end },
  { "^'<eof>' expected near '(%a+)'", function(near)
    return "An extra `" .. near .. "`", "There's one `" .. near .. "` too many. Try removing it."
  end },
}

-- err: { message, object, line } from sandbox.call or compile.
-- known: names that exist (for "did you mean").
-- Returns { title, text, object, line, raw }.
function errors.explain(err, known)
  local msg = err.message or ""
  local near_eof = msg:find("near '<eof>'", 1, true)
  for _, rule in ipairs(rules) do
    local caps = { msg:match(rule[1]) }
    if caps[1] then
      caps[#caps + 1] = known
      local title, text = rule[2](unpack(caps))
      if near_eof and not text:find("end") then text = text .. " (It's near the end of the file.)" end
      return { title = title, text = text, object = err.object, line = err.line, raw = err.raw or msg }
    end
  end
  return { title = "Something went wrong", text = msg, object = err.object, line = err.line, raw = err.raw or msg }
end

return errors
