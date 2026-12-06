-- Colours, fonts and sizes for the editor. Everything visible reads from
-- here, so a theme change or a bigger interface size is one call:
--   theme.apply("night", 1.1)
local theme = {}

function theme.hex(h, a)
  h = h:gsub("#", "")
  local r = tonumber(h:sub(1, 2), 16) / 255
  local g = tonumber(h:sub(3, 4), 16) / 255
  local b = tonumber(h:sub(5, 6), 16) / 255
  local alpha = #h >= 8 and tonumber(h:sub(7, 8), 16) / 255 or 1
  return { r, g, b, a or alpha }
end

function theme.alpha(c, a) return { c[1], c[2], c[3], (c[4] or 1) * a } end

function theme.mix(a, b, t)
  return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t,
    (a[4] or 1) + ((b[4] or 1) - (a[4] or 1)) * t }
end

-- The palettes. Each page has its own colour, used for its tab and accents.
theme.palettes = {
  night = {
    name = "Night",
    light = false,
    window = "#15121E", panel = "#1E1A2B", panel_header = "#231E33", surface = "#2B2440",
    surface_hover = "#352D4E", surface_active = "#40375C", border = "#372F4F", border_strong = "#4A4068",
    text = "#F2EDFF", text_muted = "#B4AACF", text_faint = "#7B7197",
    accent = "#FF7A6B", on_accent = "#1A1222", focus = "#A98BFF",
    coral = "#FF7A6B", peach = "#FFAD6B", sunflower = "#FFD166", mint = "#7EE0A1",
    teal = "#4FD6C8", sky = "#6CB8FF", lavender = "#B79CFF", pink = "#FF8FC8",
    success = "#7EE0A1", warning = "#FFD166", danger = "#FF5C70",
    shadow = "#00000066", selection = "#7B5CFF55",
  },
  day = {
    name = "Day",
    light = true,
    window = "#EFEAF7", panel = "#FFFFFF", panel_header = "#F7F3FC", surface = "#EEE7F8",
    surface_hover = "#E4DAF3", surface_active = "#D8CBEE", border = "#DDD3EC", border_strong = "#C6B8DE",
    text = "#22192F", text_muted = "#5E5378", text_faint = "#968BAD",
    accent = "#EE5A4A", on_accent = "#FFFFFF", focus = "#7A5CF0",
    coral = "#EE5A4A", peach = "#E9883A", sunflower = "#D99A00", mint = "#22A55B",
    teal = "#119C8F", sky = "#2E86E0", lavender = "#7A5CF0", pink = "#D6488F",
    success = "#22A55B", warning = "#D99A00", danger = "#E23A50",
    shadow = "#3A285A33", selection = "#7A5CF040",
  },
}
theme.order = { "night", "day" }

-- Which colour each page wears.
theme.page_colors = { home = "accent", play = "coral", code = "lavender", art = "pink", map = "mint",
  sound = "sunflower", share = "sky" }

local FONT_FILES = {
  regular = "assets/fonts/Inter-Regular.ttf",
  medium = "assets/fonts/Inter-Medium.ttf",
  semibold = "assets/fonts/Inter-SemiBold.ttf",
  mono = "assets/fonts/JetBrainsMono-Regular.ttf",
  mono_bold = "assets/fonts/JetBrainsMono-Bold.ttf",
  mono_italic = "assets/fonts/JetBrainsMono-Italic.ttf",
}

-- Sizes at 100%. The interface size setting multiplies them.
local FONT_SIZES = {
  small = { "regular", 12 }, body = { "regular", 14 }, label = { "medium", 14 },
  heading = { "semibold", 17 }, title = { "semibold", 24 }, hero = { "semibold", 34 },
  mono = { "mono", 14 }, mono_small = { "mono", 12 }, mono_bold = { "mono_bold", 14 },
  mono_italic = { "mono_italic", 14 },
}

local METRICS = {
  pad = 12, gap = 8, row = 32, small_row = 26, radius = 8,
  top_bar = 52, status_bar = 28, scrollbar = 8,
}

local font_cache = {}

local function make_font(kind, size)
  local key = kind .. ":" .. size
  if not font_cache[key] then
    local dpi = love.graphics.getDPIScale()
    local ok, f = pcall(love.graphics.newFont, FONT_FILES[kind], size, "normal", dpi)
    if not ok then f = love.graphics.newFont(size) end
    f:setFilter("linear", "linear")
    font_cache[key] = f
  end
  return font_cache[key]
end

theme.colors, theme.fonts, theme.m = {}, {}, {}
theme.zoom = 1
theme.name = "night"

-- Sets the palette and interface size.
function theme.apply(name, zoom)
  theme.name = theme.palettes[name] and name or "night"
  theme.zoom = math.max(0.75, math.min(1.75, zoom or theme.zoom or 1))
  local p = theme.palettes[theme.name]
  local c = theme.colors
  for k in pairs(c) do c[k] = nil end
  for k, v in pairs(p) do
    if type(v) == "string" and v:sub(1, 1) == "#" then c[k] = theme.hex(v) else c[k] = v end
  end
  for name2, spec in pairs(FONT_SIZES) do
    theme.fonts[name2] = make_font(spec[1], math.floor(spec[2] * theme.zoom + 0.5))
  end
  for k, v in pairs(METRICS) do theme.m[k] = math.floor(v * theme.zoom + 0.5) end
end

-- A font at any size (scaled by the interface size): theme.font("mono", 15).
-- kinds: regular, medium, semibold, mono, mono_bold, mono_italic
function theme.font(kind, size)
  return make_font(kind, math.floor(size * theme.zoom + 0.5))
end

-- The colour of a page (for its tab and highlights).
function theme.page_color(page)
  return theme.colors[theme.page_colors[page] or "accent"] or theme.colors.accent
end

return theme
