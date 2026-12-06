-- A tiny test runner. Each test file returns { name = function() ... end }.
-- Inside a test: check(cond, message) and equal(actual, expected, message).
-- Returns how many tests failed. Run with: love src --test
local FILES = {
  "tests.test_rect",
  "tests.test_textedit",
  "tests.test_serialize",
  "tests.test_history",
  "tests.test_commands",
  "tests.test_project",
  "tests.test_engine",
  "tests.test_code",
  "tests.test_art",
  "tests.test_map",
  "tests.test_sound",
  "tests.test_share",
  "tests.test_feel",
}

local function show(v)
  if type(v) == "string" then return string.format("%q", v) end
  return tostring(v)
end

return function()
  local passed, failed = 0, 0
  local function fail(msg) error(msg, 3) end
  _G.check = function(cond, msg) if not cond then fail("check failed" .. (msg and (": " .. tostring(msg)) or "")) end end
  _G.equal = function(actual, expected, msg)
    if actual ~= expected then
      fail("expected " .. show(expected) .. ", got " .. show(actual) .. (msg and (" (" .. msg .. ")") or ""))
    end
  end
  for _, file in ipairs(FILES) do
    local ok, tests = pcall(require, file)
    if not ok then
      print("FAIL " .. file .. " didn't load: " .. tostring(tests))
      failed = failed + 1
    else
      local names = {}
      for name in pairs(tests) do names[#names + 1] = name end
      table.sort(names)
      for _, name in ipairs(names) do
        local ok2, err = pcall(tests[name])
        if ok2 then
          passed = passed + 1
        else
          failed = failed + 1
          print("FAIL " .. file .. " › " .. name)
          print("     " .. tostring(err))
        end
      end
    end
  end
  _G.check, _G.equal = nil, nil
  print(string.format("%d passed, %d failed", passed, failed))
  return failed
end
