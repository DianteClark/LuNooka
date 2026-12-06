-- Ready-made sound effects, made from scratch when first played, so a
-- game can play("coin") before it has any sounds of its own.
local sfx = {}

local RATE = 22050

-- wave: "square" | "triangle" | "sine" | "noise" | "saw"
-- f0 → f1: pitch slides across the sound. notes: steps through pitches.
sfx.PRESETS = {
  jump    = { wave = "square", f0 = 280, f1 = 620, dur = 0.16, vol = 0.32 },
  coin    = { wave = "square", notes = { 988, 1319 }, dur = 0.2, vol = 0.28 },
  hit     = { wave = "noise", f0 = 900, f1 = 120, dur = 0.16, vol = 0.45 },
  blip    = { wave = "triangle", f0 = 660, f1 = 660, dur = 0.07, vol = 0.4 },
  shoot   = { wave = "saw", f0 = 900, f1 = 180, dur = 0.14, vol = 0.25 },
  explode = { wave = "noise", f0 = 500, f1 = 40, dur = 0.6, vol = 0.55 },
  powerup = { wave = "square", notes = { 523, 659, 784, 1047 }, dur = 0.36, vol = 0.26 },
  lose    = { wave = "triangle", notes = { 392, 330, 262, 196 }, dur = 0.6, vol = 0.45 },
  select  = { wave = "sine", notes = { 784, 1175 }, dur = 0.12, vol = 0.4 },
}

sfx.ORDER = { "jump", "coin", "hit", "blip", "shoot", "explode", "powerup", "lose", "select" }

local function wave_at(kind, phase, state)
  if kind == "square" then return phase % 1 < 0.5 and 1 or -1
  elseif kind == "triangle" then return 1 - 4 * math.abs((phase % 1) - 0.5)
  elseif kind == "saw" then return 2 * (phase % 1) - 1
  elseif kind == "sine" then return math.sin(phase * math.pi * 2)
  else -- noise: a new random value each cycle
    local cycle = math.floor(phase)
    if cycle ~= state.cycle then state.cycle, state.value = cycle, love.math.random() * 2 - 1 end
    return state.value
  end
end

-- Makes the SoundData for one preset.
function sfx.make(p)
  local n = math.floor(p.dur * RATE)
  local data = love.sound.newSoundData(n, RATE, 16, 1)
  local phase, state = 0, {}
  for i = 0, n - 1 do
    local t = i / n
    local f
    if p.notes then
      f = p.notes[math.min(#p.notes, math.floor(t * #p.notes) + 1)]
    else
      f = p.f0 + (p.f1 - p.f0) * t
    end
    phase = phase + f / RATE
    local env = math.min(1, i / (RATE * 0.004)) * (1 - t) ^ 1.6
    data:setSample(i, wave_at(p.wave, phase, state) * env * p.vol)
  end
  return data
end

local sources = {}

function sfx.play(name, volume, pitch)
  if not (love.audio and love.sound) then return false end
  local p = sfx.PRESETS[name]
  if not p then return false end
  if not sources[name] then sources[name] = love.audio.newSource(sfx.make(p), "static") end
  local s = sources[name]:clone()
  s:setVolume(math.max(0, math.min(1, volume or 1)))
  s:setPitch(math.max(0.25, math.min(4, pitch or 1)))
  s:play()
  return true
end

function sfx.stop_all()
  if love.audio then love.audio.stop() end
end

return sfx
