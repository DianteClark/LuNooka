-- Plays sounds: the ready-made ones, the game's own (from the Sound page),
-- and looping music. Sounds are made the first time they're played.
local synth = require("engine.synth")

local sfx = {}

-- The ready-made sounds, as synth settings.
sfx.PRESETS = {
  jump    = { wave = "square", pitch = 280, pitch_end = 620, length = 0.16, volume = 0.32 },
  coin    = { wave = "square", pitch = 988, pitch_end = 988, length = 0.2, volume = 0.28, arp = { 0, 5 } },
  hit     = { wave = "noise", pitch = 900, pitch_end = 120, length = 0.16, volume = 0.45 },
  blip    = { wave = "triangle", pitch = 660, pitch_end = 660, length = 0.07, volume = 0.4 },
  shoot   = { wave = "saw", pitch = 900, pitch_end = 180, length = 0.14, volume = 0.25 },
  explode = { wave = "noise", pitch = 500, pitch_end = 40, length = 0.6, volume = 0.55 },
  powerup = { wave = "square", pitch = 523, pitch_end = 523, length = 0.36, volume = 0.26, arp = { 0, 4, 7, 12 } },
  lose    = { wave = "triangle", pitch = 392, pitch_end = 392, length = 0.6, volume = 0.45, arp = { 0, -3, -7, -12 } },
  select  = { wave = "sine", pitch = 784, pitch_end = 784, length = 0.12, volume = 0.4, arp = { 0, 7 } },
}
sfx.ORDER = { "jump", "coin", "hit", "blip", "shoot", "explode", "powerup", "lose", "select" }

local function can_play() return love.audio ~= nil and love.sound ~= nil end

-- A list of samples → something that can be played.
function sfx.source(buf, n, kind)
  local data = love.sound.newSoundData(math.max(1, n), synth.RATE, 16, 1)
  for i = 1, n do data:setSample(i - 1, buf[i] or 0) end
  return love.audio.newSource(data, kind or "static")
end

local cache = {} -- key → Source

local function key_of(p)
  local parts = { p.wave }
  for _, spec in ipairs(synth.PARAMS) do parts[#parts + 1] = string.format("%.4f", tonumber(p[spec[1]]) or spec[2]) end
  if p.arp then parts[#parts + 1] = table.concat(p.arp, ",") end
  return table.concat(parts, "|")
end

-- Plays a sound from its settings.
function sfx.play_params(p, volume, pitch)
  if not can_play() then return false end
  local k = key_of(p)
  if not cache[k] then
    local buf, n = synth.render_effect(p)
    cache[k] = sfx.source(buf, n)
  end
  local s = cache[k]:clone()
  s:setVolume(math.max(0, math.min(1, volume or 1)))
  s:setPitch(math.max(0.25, math.min(4, pitch or 1)))
  s:play()
  return true
end

function sfx.play(name, volume, pitch)
  local p = sfx.PRESETS[name]
  if not p then return false end
  return sfx.play_params(p, volume, pitch)
end

-- ------------------------------------------------------------------ music ---

local music = { source = nil, key = nil }

local function song_key(song)
  local parts = { song.tempo, song.bars }
  for _, t in ipairs(song.tracks) do
    parts[#parts + 1] = t.instrument .. (t.mute and "m" or "") .. t.volume
    for _, n in ipairs(t.notes) do parts[#parts + 1] = n[1] .. ":" .. n[2] .. ":" .. n[3] end
  end
  return table.concat(parts, ",")
end

-- Plays a song over and over (song: from synth.song). Same song: carries on.
function sfx.music(song, volume)
  if not can_play() then return false end
  local k = song_key(song)
  if music.key == k and music.source and music.source:isPlaying() then return true end
  sfx.stop_music()
  local buf, n = synth.render_song(song)
  local src = sfx.source(buf, n, "static")
  src:setLooping(true)
  src:setVolume(math.max(0, math.min(1, volume or 0.8)))
  src:play()
  music.source, music.key = src, k
  return true
end

function sfx.stop_music()
  if music.source then music.source:stop() end
  music.source, music.key = nil, nil
end

-- Where the music is, in seconds (for the playhead).
function sfx.music_time()
  return music.source and music.source:isPlaying() and music.source:tell("seconds") or nil
end

function sfx.stop_all()
  sfx.stop_music()
  if love.audio then love.audio.stop() end
end

return sfx
