local serialize = require("util.serialize")

return {
  round_trip = function()
    local t = { name = "Fruit \"Drop\"\nv2", size = { 128, 96 }, ok = true, speed = 1.5, ["with space"] = 1 }
    local back = serialize.decode(serialize.encode(t))
    equal(back.name, t.name)
    equal(back.size[2], 96)
    equal(back.ok, true)
    equal(back.speed, 1.5)
    equal(back["with space"], 1)
  end,

  decode_has_no_access_to_anything = function()
    local v, err = serialize.decode("return os.exit()")
    equal(v, nil)
    check(err, "it fails instead of running")
  end,

  same_input_same_output = function()
    local t = { b = 1, a = 2, c = { z = 1, y = 2 } }
    equal(serialize.encode(t), serialize.encode(t))
    check(serialize.encode(t):find("a = 2", 1, true) < serialize.encode(t):find("b = 1", 1, true), "keys are sorted")
  end,
}
