local Edit = require("ui.textedit")

return {
  typing_and_backspace = function()
    local e = Edit.new("")
    e:insert("Fruit")
    e:insert(" Drop")
    equal(e.text, "Fruit Drop")
    e:backspace()
    equal(e.text, "Fruit Dro")
    e:backspace(true)
    equal(e.text, "Fruit ")
  end,

  selection_replaces = function()
    local e = Edit.new("hello world")
    e:select_word(2)
    equal(e:selected_text(), "hello")
    e:insert("goodbye")
    equal(e.text, "goodbye world")
  end,

  moves_by_word = function()
    local e = Edit.new("one two three")
    e:move("home")
    e:move("right", false, true)
    equal(e.cursor, 3)
    e:move("right", true, true)
    equal(e:selected_text(), " two")
  end,

  unicode_is_one_character = function()
    local e = Edit.new("café")
    equal(e:length(), 4)
    e:backspace()
    equal(e.text, "caf")
  end,

  max_length = function()
    local e = Edit.new("abc")
    e:insert("defgh", 5)
    equal(e.text, "abcde")
  end,
}
