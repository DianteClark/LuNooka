local commands = require("app.commands")

return {
  parse_keys = function()
    local s = commands.parse("ctrl+shift+p")
    equal(s.key, "p")
    check(s.ctrl and s.shift and not s.alt)
  end,

  fuzzy_prefers_word_starts = function()
    check(commands.fuzzy("ng", "New game") > commands.fuzzy("ng", "Settings"), "N…g of New game beats …ng…")
    equal(commands.fuzzy("xyz", "Save"), nil)
    check(commands.fuzzy("sv", "Save"))
  end,

  key_text_is_friendly = function()
    local t = commands.key_text("ctrl+s")
    check(t == "Ctrl+S" or t == "Cmd+S", t)
  end,
}
