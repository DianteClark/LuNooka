-- Makes sounds from a handful of settings, and songs from notes. Works on
-- plain lists of numbers, so it runs (and is tested) without any audio.
local synth = {}

synth.RATE = 22050
synth.WAVES = { "square", "triangle", "saw", "sine", "noise" }

-- Every setting of a sound effect, with its default and its range.
synth.PARAMS = {
  { "pitch", 440, 40, 2000, "How high it starts (in Hz)" },
  { "pitch_end", 440, 40, 2000, "How high it ends: lower falls, higher rises" },
  { "length", 0.2, 0.02, 2, "How long it lasts, in seconds" },
  { "attack", 0.005, 0, 0.5, "How long it takes to get loud (0 is a sharp start)" },
  { "fade", 1.6, 0.2, 5, "How quickly it fades (bigger is quicker)" },
  { "vibrato", 0, 0, 0.5, "How much the pitch wobbles" },
  { "vibrato_speed", 8, 1, 30, "How fast it wobbles" },
  { "volume", 0.5, 0, 1, "How loud" },
}

-- Fills in anything missing.
function synth.effect(p)
  p = type(p) == "table" and p or {}
  local out = { wave = p.wave, arp = p.arp }
  local ok = false
  for _, w in ipairs(synth.WAVES) do if w == p.wave then ok = true end end
  if not ok then out.wave = "square" end
  for _, spec in ipairs(synth.PARAMS) do
    local v = tonumber(p[spec[1]]) or spec[2]
    out[spec[1]] = math.max(spec[3], math.min(spec[4], v))
  end
  if type(out.arp) ~= "table" then out.arp = nil end
  return out
end

local function wave_value(kind, phase, st)
  if kind == "square" then return phase % 1 < 0.5 and 1 or -1
  elseif kind == "triangle" then return 1 - 4 * math.abs((phase % 1) - 0.5)
  elseif kind == "saw" then return 2 * (phase % 1) - 1
  elseif kind == "sine" then return math.sin(phase * math.pi * 2)
  else
    local cycle = math.floor(phase)
    if cycle ~= st.cycle then st.cycle, st.value = cycle, st.random() * 2 - 1 end
    return st.value
  end
end

local function random_source(seed)
  local s = seed or 12345
  return function()
    s = (s * 1103515245 + 12345) % 2147483648
    return s / 2147483648
  end
end

-- Adds one sound into `buf` (a list of numbers) starting at sample `at`.
-- p: effect settings. Returns how many samples it took.
function synth.add(buf, at, p, gain)
  p = synth.effect(p)
  gain = gain or 1
  local rate = synth.RATE
  local n = math.floor(p.length * rate)
  local phase, st = 0, { random = random_source(math.floor(p.pitch * 7 + p.length * 1000)) }
  local attack = math.max(1, math.floor(p.attack * rate))
  local arp = p.arp
  for i = 0, n - 1 do
    local t = i / n
    local f = p.pitch + (p.pitch_end - p.pitch) * t
    if arp and #arp > 0 then f = f * 2 ^ ((arp[math.min(#arp, math.floor(t * #arp) + 1)] or 0) / 12) end
    if p.vibrato > 0 then f = f * (1 + math.sin(i / rate * p.vibrato_speed * math.pi * 2) * p.vibrato * 0.25) end
    phase = phase + f / rate
    local env = math.min(1, i / attack) * (1 - t) ^ p.fade
    local k = at + i
    buf[k] = (buf[k] or 0) + wave_value(p.wave, phase, st) * env * p.volume * gain
  end
  return n
end

function synth.render_effect(p)
  local buf = {}
  local n = synth.add(buf, 1, p)
  for i = 1, n do buf[i] = buf[i] or 0 end
  return buf, n
end

-- ----------------------------------------------------------------- songs ---

synth.TRACKS = 4
synth.INSTRUMENTS = {
  { name = "Lead", wave = "square", fade = 0.8, attack = 0.005, volume = 0.32 },
  { name = "Soft", wave = "triangle", fade = 0.6, attack = 0.01, volume = 0.5 },
  { name = "Bass", wave = "saw", fade = 0.5, attack = 0.003, volume = 0.35 },
  { name = "Bell", wave = "sine", fade = 2.4, attack = 0.002, volume = 0.5 },
  { name = "Drum", wave = "noise", fade = 3, attack = 0.001, volume = 0.45 },
}

function synth.instrument(name)
  for _, ins in ipairs(synth.INSTRUMENTS) do if ins.name == name then return ins end end
  return synth.INSTRUMENTS[1]
end

-- A new, empty song.
function synth.new_song()
  return {
    tempo = 120, bars = 4, steps = 4, -- steps per beat; 4 beats a bar
    tracks = {
      { instrument = "Lead", volume = 1, notes = {} },
      { instrument = "Bass", volume = 1, notes = {} },
      { instrument = "Soft", volume = 1, notes = {} },
      { instrument = "Drum", volume = 1, notes = {} },
    },
  }
end

-- Cleans up a song read from a file.
function synth.song(d)
  local s = synth.new_song()
  if type(d) ~= "table" then return s end
  s.tempo = math.max(40, math.min(300, tonumber(d.tempo) or 120))
  s.bars = math.max(1, math.min(64, math.floor(tonumber(d.bars) or 4)))
  for i = 1, synth.TRACKS do
    local t = type(d.tracks) == "table" and d.tracks[i]
    if type(t) == "table" then
      s.tracks[i].instrument = synth.instrument(t.instrument).name
      s.tracks[i].volume = math.max(0, math.min(1, tonumber(t.volume) or 1))
      s.tracks[i].mute = t.mute == true
      for _, n in ipairs(type(t.notes) == "table" and t.notes or {}) do
        local step, pitch, len = tonumber(n[1]), tonumber(n[2]), tonumber(n[3])
        if step and pitch and len then s.tracks[i].notes[#s.tracks[i].notes + 1] = { step, pitch, len } end
      end
    end
  end
  return s
end

function synth.step_seconds(song) return 60 / song.tempo / song.steps end
function synth.total_steps(song) return song.bars * 4 * song.steps end

-- A note number (60 is middle C) → Hz.
function synth.hz(note) return 440 * 2 ^ ((note - 69) / 12) end

local NAMES = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" }
function synth.note_name(note)
  return NAMES[note % 12 + 1] .. (math.floor(note / 12) - 1)
end

-- Every sample of a song, once through.
function synth.render_song(song)
  local rate = synth.RATE
  local step = synth.step_seconds(song)
  local total = math.floor(synth.total_steps(song) * step * rate)
  local buf = {}
  for _, t in ipairs(song.tracks) do
    if not t.mute and t.volume > 0 then
      local ins = synth.instrument(t.instrument)
      for _, n in ipairs(t.notes) do
        local at = math.floor(n[1] * step * rate) + 1
        local f = synth.hz(n[2])
        if ins.wave == "noise" then f = f * 8 end
        synth.add(buf, at, { wave = ins.wave, pitch = f, pitch_end = f, length = math.max(0.03, n[3] * step),
          attack = ins.attack, fade = ins.fade, volume = ins.volume }, t.volume)
      end
    end
  end
  -- Notes that run past the end wrap round to the start, so loops are smooth.
  for i = total + 1, #buf do
    if buf[i] then
      local j = (i - 1) % total + 1
      buf[j] = (buf[j] or 0) + buf[i]
      buf[i] = nil
    end
  end
  for i = 1, total do
    local v = buf[i] or 0
    buf[i] = v > 1 and 1 or (v < -1 and -1 or v)
  end
  return buf, total
end

-- Ready-made starting points for sound effects. Each call gives a slightly
-- different take (pass a random function), like sfxr.
function synth.preset(kind, rnd)
  rnd = rnd or math.random
  local function between(a, b) return a + (b - a) * rnd() end
  local w = { "square", "triangle", "saw", "sine" }
  if kind == "coin" then
    local p = between(700, 1200)
    return { wave = "square", pitch = p, pitch_end = p, length = between(0.15, 0.3), fade = 1.4, volume = 0.4, arp = { 0, 5 } }
  elseif kind == "jump" then
    local p = between(200, 400)
    return { wave = rnd() < 0.7 and "square" or "triangle", pitch = p, pitch_end = p * between(1.8, 3), length = between(0.12, 0.25),
      fade = 1.4, volume = 0.4 }
  elseif kind == "hit" then
    return { wave = rnd() < 0.6 and "noise" or "saw", pitch = between(500, 1200), pitch_end = between(60, 200),
      length = between(0.1, 0.25), fade = 2, volume = 0.5 }
  elseif kind == "shoot" then
    local p = between(700, 1400)
    return { wave = rnd() < 0.5 and "saw" or "square", pitch = p, pitch_end = p * between(0.15, 0.35), length = between(0.1, 0.25),
      fade = 1.5, volume = 0.35 }
  elseif kind == "explode" then
    return { wave = "noise", pitch = between(300, 700), pitch_end = between(30, 80), length = between(0.4, 0.9), fade = 1.2, volume = 0.6 }
  elseif kind == "powerup" then
    local p = between(300, 600)
    return { wave = rnd() < 0.5 and "square" or "triangle", pitch = p, pitch_end = p * between(1, 1.6), length = between(0.3, 0.6),
      fade = 1, volume = 0.4, arp = { 0, 4, 7, 12 } }
  elseif kind == "blip" then
    local p = between(400, 1000)
    return { wave = rnd() < 0.5 and "sine" or "triangle", pitch = p, pitch_end = p, length = between(0.05, 0.1), fade = 1, volume = 0.5 }
  elseif kind == "lose" then
    local p = between(300, 450)
    return { wave = "triangle", pitch = p, pitch_end = p * 0.5, length = between(0.5, 0.8), fade = 0.8, volume = 0.5, arp = { 0, -2, -4, -7 } }
  else
    local p = between(100, 1500)
    return { wave = w[math.floor(rnd() * #w) + 1], pitch = p, pitch_end = between(60, 1800), length = between(0.08, 0.6),
      attack = rnd() < 0.3 and between(0, 0.1) or 0.005, fade = between(0.5, 3), vibrato = rnd() < 0.3 and between(0, 0.3) or 0,
      vibrato_speed = between(4, 20), volume = 0.45 }
  end
end

synth.PRESETS = { "coin", "jump", "hit", "shoot", "explode", "powerup", "blip", "lose", "random" }

return synth
