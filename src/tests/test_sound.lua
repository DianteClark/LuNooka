local synth = require("engine.synth")
local world = require("engine.world")

local function loudest(buf)
  local m = 0
  for _, v in ipairs(buf) do m = math.max(m, math.abs(v)) end
  return m
end

return {
  effects_have_the_right_length = function()
    local buf, n = synth.render_effect({ wave = "square", pitch = 440, length = 0.5 })
    equal(n, math.floor(0.5 * synth.RATE))
    check(loudest(buf) > 0.1, "it makes a sound")
  end,

  settings_are_kept_in_range = function()
    local p = synth.effect({ wave = "kazoo", pitch = 99999, volume = -3 })
    equal(p.wave, "square")
    equal(p.pitch, 2000)
    equal(p.volume, 0)
  end,

  every_preset_works = function()
    for _, kind in ipairs(synth.PRESETS) do
      local buf = synth.render_effect(synth.preset(kind))
      check(loudest(buf) > 0.01, kind)
    end
  end,

  songs_put_notes_in_the_right_place = function()
    local song = synth.new_song()
    song.tempo, song.bars = 120, 1
    song.tracks[1].notes = { { 8, 60, 2 } } -- halfway through the bar
    local buf, n = synth.render_song(song)
    equal(n, math.floor(2 * synth.RATE), "one bar at 120 is 2 seconds")
    check(math.abs(buf[math.floor(n * 0.25)]) < 0.0001, "quiet before the note")
    check(loudest({ unpack(buf, math.floor(n / 2) + 10, math.floor(n / 2) + 2000) }) > 0.05, "the note")
    equal(synth.note_name(60), "C4")
  end,

  songs_survive_saving = function()
    local d = synth.song({ tempo = 999, bars = 2, tracks = { { instrument = "Bell", notes = { { 0, 64, 1 }, { "x" } } } } })
    equal(d.tempo, 300)
    equal(d.tracks[1].instrument, "Bell")
    equal(#d.tracks[1].notes, 1, "broken notes are left out")
  end,

  games_use_their_own_sounds = function()
    local w = world.new({
      sources = { { name = "Game", text = 'function create() play("Zap") music("Theme") end' } },
      sounds = { Zap = { kind = "effect", params = synth.effect({}) }, Theme = { kind = "song", song = synth.new_song() } },
    })
    equal(w.error, nil)
    equal(w.music_name, "Theme")
    local w2 = world.new({ sources = { { name = "Game", text = 'play("Theme")' } },
      sounds = { Theme = { kind = "song", song = synth.new_song() } } })
    check(w2.error and w2.error.text:find("music(", 1, true), w2.error and w2.error.text)
    local w3 = world.new({ sources = { { name = "Game", text = 'music("Thme")' } },
      sounds = { Theme = { kind = "song", song = synth.new_song() } } })
    check(w3.error and w3.error.text:find("Did you mean \"Theme\"", 1, true), w3.error and w3.error.text)
  end,
}
