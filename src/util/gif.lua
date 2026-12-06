-- Makes animated GIFs from frames of pixels, a little at a time so the
-- app doesn't freeze while it works:
--   local job = gif.new(frames, { delay = 5, scale = 2 })  -- delay in 1/100 s
--   repeat local done, progress = job:step(0.01) until done
--   local bytes = job.result
-- frames: a list of objects with :getWidth(), :getHeight(), :getPixel(x, y)
-- (LÖVE ImageData), all the same size.
local gif = {}
local Job = {}
Job.__index = Job

local char, floor = string.char, math.floor
local band, bor, lshift, rshift = bit.band, bit.bor, bit.lshift, bit.rshift

local function u16(n) return char(n % 256, floor(n / 256) % 256) end

-- The colours used, up to 256. More than that are rounded to a smaller set.
local function build_palette(frames, step)
  local seen, list = {}, {}
  local function key(r, g, b) return floor(r * 255 + 0.5) * 65536 + floor(g * 255 + 0.5) * 256 + floor(b * 255 + 0.5) end
  local rounded = false
  for _, f in ipairs(frames) do
    local w, h = f:getWidth(), f:getHeight()
    for y = 0, h - 1, step do
      for x = 0, w - 1, step do
        local r, g, b = f:getPixel(x, y)
        local k = key(r, g, b)
        if not seen[k] then
          seen[k] = true
          list[#list + 1] = k
          if #list > 256 then rounded = true break end
        end
      end
      if rounded then break end
    end
    if rounded then break end
  end
  if rounded then
    -- 6 levels each of red, green and blue (216 colours).
    list = {}
    for r = 0, 5 do for g = 0, 5 do for b = 0, 5 do
      list[#list + 1] = floor(r * 51) * 65536 + floor(g * 51) * 256 + floor(b * 51)
    end end end
  end
  return list, rounded
end

function gif.new(frames, opts)
  opts = opts or {}
  local job = setmetatable({ frames = frames, delay = opts.delay or 5, scale = math.max(1, floor(opts.scale or 1)),
    out = {}, index = 0, done = false }, Job)
  job.co = coroutine.create(function() job:run() end)
  return job
end

-- LZW-squashes a list of colour numbers (0-255) the GIF way.
local function lzw(indices, n, out)
  local min_code = 8
  local clear, stop = 256, 257
  local bits, next_code = 9, 258
  local dict = {}
  local buf, buf_bits = 0, 0
  local bytes = {}
  local function emit(code)
    buf = bor(buf, lshift(code, buf_bits))
    buf_bits = buf_bits + bits
    while buf_bits >= 8 do
      bytes[#bytes + 1] = char(band(buf, 255))
      buf = rshift(buf, 8)
      buf_bits = buf_bits - 8
    end
  end
  emit(clear)
  local prefix = indices[1]
  for i = 2, n do
    local c = indices[i]
    local k = prefix * 256 + c
    local code = dict[k]
    if code then
      prefix = code
    else
      emit(prefix)
      if next_code < 4096 then
        dict[k] = next_code
        next_code = next_code + 1
        if next_code > lshift(1, bits) and bits < 12 then bits = bits + 1 end
      else
        emit(clear)
        dict, bits, next_code = {}, 9, 258
      end
      prefix = c
    end
    if i % 4096 == 0 then coroutine.yield() end
  end
  emit(prefix)
  emit(stop)
  if buf_bits > 0 then bytes[#bytes + 1] = char(band(buf, 255)) end
  out[#out + 1] = char(min_code)
  local data = table.concat(bytes)
  for p = 1, #data, 255 do
    local chunk = data:sub(p, p + 254)
    out[#out + 1] = char(#chunk) .. chunk
  end
  out[#out + 1] = "\0"
end

function Job:run()
  local frames, scale = self.frames, self.scale
  local fw, fh = frames[1]:getWidth(), frames[1]:getHeight()
  local w, h = fw * scale, fh * scale
  local pal, rounded = build_palette(frames, 1)
  local lookup = {}
  for i, k in ipairs(pal) do lookup[k] = i - 1 end
  local out = self.out
  out[#out + 1] = "GIF89a" .. u16(w) .. u16(h) .. char(0xF7, 0, 0)
  for i = 1, 256 do
    local k = pal[i] or 0
    out[#out + 1] = char(floor(k / 65536) % 256, floor(k / 256) % 256, k % 256)
  end
  -- Loop forever.
  out[#out + 1] = "\33\255\11NETSCAPE2.0\3\1" .. u16(0) .. "\0"
  for fi, f in ipairs(frames) do
    out[#out + 1] = "\33\249\4\0" .. u16(self.delay) .. "\0\0"
    out[#out + 1] = "\44" .. u16(0) .. u16(0) .. u16(w) .. u16(h) .. "\0"
    local indices, n = {}, 0
    local row = {}
    for y = 0, fh - 1 do
      for x = 0, fw - 1 do
        local r, g, b = f:getPixel(x, y)
        local k
        if rounded then
          k = floor(r * 5 + 0.5) * 51 * 65536 + floor(g * 5 + 0.5) * 51 * 256 + floor(b * 5 + 0.5) * 51
        else
          k = floor(r * 255 + 0.5) * 65536 + floor(g * 255 + 0.5) * 256 + floor(b * 255 + 0.5)
        end
        row[x + 1] = lookup[k] or 0
      end
      for _ = 1, scale do
        for x = 1, fw do
          local v = row[x]
          for _ = 1, scale do n = n + 1 indices[n] = v end
        end
      end
    end
    lzw(indices, n, out)
    self.index = fi
    coroutine.yield()
  end
  out[#out + 1] = ";"
  self.result = table.concat(out)
end

-- Works for about `budget` seconds. Returns done, progress (0 to 1).
function Job:step(budget)
  if self.done then return true, 1 end
  local clock = love and love.timer and love.timer.getTime or os.clock
  local stop = clock() + (budget or 0.01)
  repeat
    local ok, err = coroutine.resume(self.co)
    if not ok then error(err) end
    if coroutine.status(self.co) == "dead" then self.done = true break end
  until clock() >= stop
  return self.done, self.done and 1 or self.index / #self.frames
end

return gif
