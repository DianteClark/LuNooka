-- Jam mode: make a game in a set time, on a surprise theme.
local jam = {}

jam.THEMES = {
  "Tiny worlds", "One button", "Opposites attract", "It's growing", "Lost and found", "Under the sea",
  "Night shift", "Only one", "Two of a kind", "Upside down", "Hide and seek", "A long way home",
  "Cozy chaos", "Rolling along", "The floor is lava", "Light and shadow", "Leftovers", "Snack time",
  "Moving day", "Weather", "Too many cats", "Rewind", "Build it up", "Falling", "Keep it alive",
  "Small spaces", "Friendly ghosts", "Sharing is caring", "In the garden", "Space mail", "Strange gifts",
  "Bigger on the inside", "Time is short", "Patterns", "Reflections", "Last one standing",
  "Out of control", "Delivery", "Bubbles", "Treasure",
}

jam.LENGTHS = {
  { label = "1 hour", seconds = 3600 },
  { label = "3 hours", seconds = 3 * 3600 },
  { label = "A weekend (48 hours)", seconds = 48 * 3600 },
}

function jam.pick(rnd, avoid)
  rnd = rnd or math.random
  local i = math.floor(rnd() * #jam.THEMES) + 1
  if jam.THEMES[i] == avoid then i = i % #jam.THEMES + 1 end
  return jam.THEMES[i]
end

function jam.new(theme, seconds, now)
  now = now or os.time()
  return { theme = theme, started = now, ends = now + seconds }
end

-- Seconds left (0 when time's up).
function jam.left(j, now)
  if type(j) ~= "table" or not tonumber(j.ends) then return nil end
  return math.max(0, j.ends - (now or os.time()))
end

-- 5400 → "1:30:00"; 90 → "1:30"
function jam.clock(seconds)
  seconds = math.max(0, math.floor(seconds))
  local h, m, s = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%d:%02d", m, s)
end

return jam
