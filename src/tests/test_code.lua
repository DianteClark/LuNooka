local Buffer = require("core.textbuffer")
local lex = require("core.lualex")
local assist = require("app.code.assist")

local function kinds(line, state)
  local out = {}
  for _, t in ipairs((lex.line(line, state))) do
    if t[1] ~= "space" then out[#out + 1] = t[1] end
  end
  return table.concat(out, " ")
end

local function labels(res, n)
  local out = {}
  for i = 1, math.min(n or 99, #res.items) do out[i] = res.items[i].label end
  return table.concat(out, ",")
end

-- Suggestions with the caret where | is.
local function complete_at(text, ctx, forced)
  local lines = Buffer.split(text)
  for l, s in ipairs(lines) do
    local at = s:find("|", 1, true)
    if at then
      lines[l] = s:sub(1, at - 1) .. s:sub(at + 1)
      return assist.complete(lines, l, at - 1, ctx, forced)
    end
  end
end

return {
  lexer_basics = function()
    equal(kinds('local x = 10 -- hi'), "keyword name op number comment")
    equal(kinds('text("hi", 4, 0x1F)'), "name op string op number op number op")
    equal(kinds('if a ~= nil then'), "keyword name op constant keyword")
    equal(kinds('s = "never ends'), "name op unfinished")
  end,

  lexer_long_comments_span_lines = function()
    local _, st = lex.line("x = 1 --[[ starts", "")
    equal(st, "c0")
    equal(kinds("still a comment", st), "comment")
    local toks, st2 = lex.line("ends ]] y = 2", st)
    equal(st2, "")
    equal(toks[1][1], "comment")
  end,

  typing_and_undo = function()
    local b = Buffer.new("hello")
    b:set_caret(1, 5)
    b:insert(" world")
    b:insert("!")
    equal(b:text(), "hello world!")
    b:undo()
    equal(b:text(), "hello", "typing in one go undoes in one go")
    b:redo()
    equal(b:text(), "hello world!")
  end,

  newlines_and_joining = function()
    local b = Buffer.new("ab")
    b:set_caret(1, 1)
    b:insert("\n")
    equal(b:count(), 2)
    equal(b.carets[1].l, 2)
    b:backspace()
    equal(b:text(), "ab")
  end,

  backspace_in_indent_goes_back_a_step = function()
    local b = Buffer.new("    x")
    b:set_caret(1, 4)
    b:backspace()
    equal(b:text(), "  x")
  end,

  backspace_removes_empty_pairs = function()
    local b = Buffer.new("f()")
    b:set_caret(1, 2)
    b:backspace(false, { ["("] = ")" })
    equal(b:text(), "f")
  end,

  many_carets_type_together = function()
    local b = Buffer.new("speed = 1\nspeed = 2\nspeed = 3")
    b:set_caret(1, 0)
    b:select_next()
    b:select_next()
    b:select_next()
    equal(#b.carets, 3)
    b:insert("pace")
    equal(b:text(), "pace = 1\npace = 2\npace = 3")
    b:undo()
    equal(b:text(), "speed = 1\nspeed = 2\nspeed = 3")
  end,

  carets_on_one_line = function()
    local b = Buffer.new("a a a")
    b:set_caret(1, 1)
    b:add_caret(1, 3)
    b:add_caret(1, 5)
    b:insert("b\n")
    equal(b:text(), "ab\n ab\n ab\n")
    equal(#b.carets, 3)
  end,

  line_tools = function()
    local b = Buffer.new("one\ntwo\nthree")
    b:set_caret(2, 1)
    b:move_lines(-1)
    equal(b:text(), "two\none\nthree")
    equal(b.carets[1].l, 1)
    b:duplicate_lines()
    equal(b:text(), "two\ntwo\none\nthree")
    b:toggle_comment()
    equal(b:line(2), "-- two")
    b:toggle_comment()
    equal(b:line(2), "two")
    b:indent()
    equal(b:line(2), "  two")
    b:outdent()
    equal(b:line(2), "two")
  end,

  find_and_replace = function()
    local b = Buffer.new("score = score + 1\nhighscore = 0")
    equal(#b:find_all("score"), 3)
    equal(#b:find_all("score", { word = true }), 2)
    equal(#b:find_all("SCORE", { case = true }), 0)
    equal(b:replace_all("score", "points", { word = true }), 2)
    equal(b:text(), "points = points + 1\nhighscore = 0")
    b:undo()
    equal(b:line(1), "score = score + 1", "replacing all undoes in one go")
  end,

  words_and_moves = function()
    local b = Buffer.new("  local speed = 10")
    b:set_caret(1, 18)
    b:move("left", false, true)
    equal(b.carets[1].c, 16)
    b:move("home")
    equal(b.carets[1].c, 2, "home goes to the first letter first")
    b:move("home")
    equal(b.carets[1].c, 0)
    b:set_caret(1, 9)
    b:select_next()
    equal(b:selected_text(), "speed")
  end,

  suggest_names = function()
    local r = complete_at("function create()\n  spa|\nend")
    equal(r.items[1].label, "spawn")
    equal(r.from, 2)
    r = complete_at("  dt|")
    check(labels(r, 3):find("distance_to"), labels(r, 5))
  end,

  suggest_events_after_function = function()
    local r = complete_at("function upd|")
    equal(r.items[1].insert, "update(dt)")
    r = complete_at("hi|", { events_used = { hit = true } })
    check(not r or r.items[1].kind ~= "event", "events already written aren't offered again")
    r = complete_at("upd|", { events_used = {} })
    equal(r.items[1].kind, "event")
    check(r.items[1].insert:find("end$"), "the whole event, with its end")
  end,

  suggest_inside_quotes = function()
    local r = complete_at('spawn("Ba|', { objects = { "Game", "Basket", "Fruit" } })
    equal(labels(r), "Basket")
    equal(r.what, "object")
    r = complete_at('use("plat|')
    equal(r.items[1].label, "platformer")
    r = complete_at('color = "co|')
    equal(r.items[1].label, "coral")
    r = complete_at('play("|')
    check(#r.items >= 5, "every sound")
    equal(complete_at('print("|'), nil)
  end,

  suggest_after_dots = function()
    local r = complete_at("game.sc|", { game_fields = { "score", "lives" } })
    equal(r.items[1].label, "score")
    r = complete_at("other.des|")
    equal(r.items[1].label, "destroy")
  end,

  suggest_ability_options = function()
    local r = complete_at('use("platformer", { ju|')
    equal(r.items[1].label, "jump")
    equal(r.items[1].insert, "jump = ")
    r = complete_at('use("move", { speed = 10, |')
    check(labels(r):find("only"), labels(r))
  end,

  no_suggestions_in_comments = function()
    equal(complete_at("-- spa|"), nil)
  end,

  signature_follows_the_arguments = function()
    local s = assist.signature({ 'spawn("Coin", 10, ' }, 1, 18)
    equal(s.name, "spawn")
    equal(s.active, 3)
    s = assist.signature({ 'use("platformer", { jump = 1 }' }, 1, 30)
    check(s.extra and s.extra:find("jumps"), "the ability's description")
    equal(assist.signature({ "x = 1" }, 1, 5), nil)
  end,

  hover_explains = function()
    local h = assist.hover({ "  play(\"coin\")" }, 1, 3)
    equal(h.name, "play(sound, volume, pitch)")
    h = assist.hover({ 'color = "coral"' }, 1, 10)
    equal(h.color, "coral")
  end,

  outline_and_game_fields = function()
    local o = assist.outline({ "function create()", "", "local function helper(a, b)", "function update(dt)" })
    equal(#o, 3)
    equal(assist.outline({ 'test("jumping", function()' })[1].params, '"jumping"', "tests show up too")
    equal(o[1].event, true)
    equal(o[2].name, "helper")
    local f = assist.game_fields({ { name = "Game", text = "score = 0\nlocal secret = 1\nfunction create()\n  lives = 3\nend" },
      { name = "Coin", text = "game.coins = game.coins + 1" } })
    equal(table.concat(f, ","), "coins,lives,score")
  end,
}
