-- Writes .zip files (stored, not squashed: pictures are already squashed,
-- and code is small). Every zip tool, and LÖVE itself, can open them.
--   local z = zip.new()
--   z:add("main.lua", text)
--   local bytes = z:finish()
local zip = {}
local Zip = {}
Zip.__index = Zip

local band, bxor, rshift = bit.band, bit.bxor, bit.rshift
local char = string.char

local CRC = {}
for i = 0, 255 do
  local c = i
  for _ = 1, 8 do
    if band(c, 1) == 1 then c = bxor(rshift(c, 1), 0xEDB88320) else c = rshift(c, 1) end
  end
  CRC[i] = c
end

function zip.crc32(s)
  local c = 0xFFFFFFFF
  for i = 1, #s do c = bxor(rshift(c, 8), CRC[band(bxor(c, s:byte(i)), 0xFF)]) end
  c = bxor(c, 0xFFFFFFFF)
  if c < 0 then c = c + 4294967296 end
  return c
end

local function u16(n) return char(n % 256, math.floor(n / 256) % 256) end
local function u32(n)
  return char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256)
end

function zip.new() return setmetatable({ parts = {}, entries = {}, offset = 0 }, Zip) end

-- A DOS date and time for "now" (zip tools show it).
local function dos_time()
  local t = os.date("*t")
  local time = t.hour * 2048 + t.min * 32 + math.floor(t.sec / 2)
  local date = (t.year - 1980) * 512 + t.month * 32 + t.day
  return time, date
end

function Zip:add(path, data)
  data = tostring(data or "")
  local crc = zip.crc32(data)
  local time, date = dos_time()
  local header = "PK\3\4" .. u16(10) .. u16(0) .. u16(0) .. u16(time) .. u16(date) .. u32(crc)
    .. u32(#data) .. u32(#data) .. u16(#path) .. u16(0) .. path
  self.entries[#self.entries + 1] = { path = path, crc = crc, size = #data, offset = self.offset, time = time, date = date }
  self.parts[#self.parts + 1] = header
  self.parts[#self.parts + 1] = data
  self.offset = self.offset + #header + #data
end

function Zip:finish()
  local central = {}
  local size = 0
  for _, e in ipairs(self.entries) do
    local rec = "PK\1\2" .. u16(20) .. u16(10) .. u16(0) .. u16(0) .. u16(e.time) .. u16(e.date) .. u32(e.crc)
      .. u32(e.size) .. u32(e.size) .. u16(#e.path) .. u16(0) .. u16(0) .. u16(0) .. u16(0) .. u32(0) .. u32(e.offset) .. e.path
    central[#central + 1] = rec
    size = size + #rec
  end
  local finish = "PK\5\6" .. u16(0) .. u16(0) .. u16(#self.entries) .. u16(#self.entries) .. u32(size)
    .. u32(self.offset) .. u16(0)
  return table.concat(self.parts) .. table.concat(central) .. finish
end

-- Where the zip inside `bytes` starts (a game is a program with a zip on
-- the end). Returns a byte position (0 is the very start), or nil.
function zip.start_of(bytes)
  local from = math.max(1, #bytes - 65557)
  local at
  local i = #bytes - 21
  while i >= from do
    if bytes:sub(i, i + 3) == "PK\5\6" then at = i break end
    i = i - 1
  end
  if not at then return nil end
  local function r32(p) local a, b, c, d = bytes:byte(p, p + 3) return a + b * 256 + c * 65536 + d * 16777216 end
  local cd_size, cd_offset = r32(at + 12), r32(at + 16)
  local start = (at - 1) - cd_size - cd_offset
  if start < 0 then return nil end
  return start
end

return zip
