-- Talking: a box at the bottom of the screen, a letter at a time. While it
-- shows, the game waits. A (Z or Space), Enter or a click goes on.
--   say("Hello!", "Cat")
--   talk([[
--     Cat: Hello there!
--     You: Hi, Cat.
--   ]])
--   ask("Want a fish?", { "Yes", "No" }, function(choice) ... end)
local palette = require("engine.palette")

local dialogue = {}

dialogue.SPEED = 40 -- letters a second

function dialogue.reset(w)
  w.dialog = { queue = {}, current = nil }
end

-- "Cat: Hello" lines → { { who, text }, ... }
function dialogue.parse(script)
  local out = {}
  for line in (tostring(script) .. "\n"):gmatch("([^\n]*)\n") do
    line = line:match("^%s*(.-)%s*$")
    if line ~= "" and not line:match("^%-%-") then
      local who, text = line:match("^([%w_ ]-):%s+(.+)$")
      if who and #who <= 16 then
        out[#out + 1] = { who = who, text = text }
      else
        out[#out + 1] = { text = line }
      end
    end
  end
  return out
end

function dialogue.install(w, api, fail)
  dialogue.reset(w)
  local function push(entry)
    w.dialog.queue[#w.dialog.queue + 1] = entry
  end
  -- say(text) or say(text, who) or say(text, who, done) or say(text, done)
  function api.say(text, who, done)
    if text == nil then fail("say() needs something to say, like say(\"Hello!\")") end
    if type(who) == "function" then who, done = nil, who end
    push({ text = tostring(text), who = who and tostring(who) or nil, done = done })
  end
  function api.talk(script, done)
    if type(script) ~= "string" then fail("talk() needs some lines in quotes, like talk(\"Cat: Hi!\")") end
    local lines = dialogue.parse(script)
    for i, l in ipairs(lines) do push({ text = l.text, who = l.who, done = i == #lines and done or nil }) end
  end
  function api.ask(question, choices, done)
    if type(choices) ~= "table" or #choices == 0 then
      fail("ask() needs choices in { }, like ask(\"Ready?\", { \"Yes\", \"No\" }, function(choice) end)")
    end
    local list = {}
    for i, c in ipairs(choices) do list[i] = tostring(c) end
    push({ text = tostring(question), choices = list, pick = 1, done = done })
  end
  function api.talking() return w.dialog.current ~= nil or #w.dialog.queue > 0 end
end

-- Returns true while something is being said (so the game waits).
function dialogue.step(w, dt)
  local d = w.dialog
  if not d.current then
    if #d.queue == 0 then return false end
    d.current = table.remove(d.queue, 1)
    d.current.shown = 0
    d.current.wait = 0.15 -- so the press that started it doesn't skip it
  end
  local c = d.current
  c.shown = math.min(#c.text, c.shown + dt * dialogue.SPEED)
  c.wait = math.max(0, c.wait - dt)
  local input = w.input
  if c.choices and c.shown >= #c.text then
    if input:pressed("up") then c.pick = (c.pick - 2) % #c.choices + 1 end
    if input:pressed("down") then c.pick = c.pick % #c.choices + 1 end
  end
  local go = c.wait <= 0 and (input:pressed("a") or input:pressed("start") or input.mouse.pressed)
  if go then
    if c.shown < #c.text then
      c.shown = #c.text
    else
      d.current = nil
      if c.done then
        if c.choices then c.done(c.pick, c.choices[c.pick]) else c.done() end
      end
    end
  end
  return true
end

function dialogue.draw(w)
  local c = w.dialog.current
  if not c then return end
  local lg = love.graphics
  local font = w:font()
  lg.setFont(font)
  local W, H = w.width, w.height
  local pad = 6
  local bw = W - pad * 2
  local _, lines = font:getWrap(c.text:sub(1, math.floor(c.shown)), bw - pad * 2)
  local _, all = font:getWrap(c.text, bw - pad * 2)
  local lh = font:getHeight() + 3
  local rows = math.max(2, #all) + (c.choices and #c.choices or 0)
  local bh = rows * lh + pad * 2
  local by = H - bh - pad
  local navy, white, yellow = palette.colors.night, palette.colors.white, palette.colors.yellow
  lg.setColor(navy[1], navy[2], navy[3], 0.94)
  lg.rectangle("fill", pad, by, bw, bh, 3, 3)
  lg.setColor(white)
  lg.rectangle("line", pad + 0.5, by + 0.5, bw - 1, bh - 1, 3, 3)
  if c.who then
    local tw = font:getWidth(c.who) + 8
    lg.setColor(navy)
    lg.rectangle("fill", pad + 4, by - lh + 2, tw, lh, 2, 2)
    lg.setColor(yellow)
    lg.rectangle("line", pad + 4.5, by - lh + 2.5, tw - 1, lh - 1, 2, 2)
    lg.print(c.who, pad + 8, by - lh + 4)
  end
  lg.setColor(white)
  for i, l in ipairs(lines) do lg.print(l, pad * 2, by + pad + (i - 1) * lh) end
  if c.choices and c.shown >= #c.text then
    for i, ch in ipairs(c.choices) do
      local y = by + pad + (#all + i - 1) * lh
      lg.setColor(i == c.pick and yellow or white)
      lg.print((i == c.pick and "> " or "  ") .. ch, pad * 3, y)
    end
  elseif c.shown >= #c.text and math.floor(love.timer.getTime() * 3) % 2 == 0 then
    lg.setColor(yellow)
    lg.print("v", pad + bw - 12, by + bh - lh)
  end
end

return dialogue
