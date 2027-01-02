-- LLLM code apparently, it looks like garbage but oh whatever
-- I can't find my original version

-- !! anim.data saves all animation information in a flag dictionary,
-- even though the files ("player_animations.yaml", etc.) are read separately for clarity

local yaml = require("src.libs.yaml")

local anim = {
    data = {},
    atlas = nil,
}

local ENTITY_TYPES = { "statics", "player_animations", "mobs" }
local ATLAS_WIDTH = 2048
local PADDING = 1 -- gap between strips, prevents bleeding

-- 1. read the yaml files and load every strip as ImageData
local strips = {}

for _, entity_type in ipairs(ENTITY_TYPES) do
    local content = love.filesystem.read("res/data/" .. entity_type .. ".yaml")
    local yaml_data = yaml.eval(content)

    if type(yaml_data) == "table" then
        local default = yaml_data.DEFAULT
        assert(default, "entity type '" .. entity_type .. "' must have a DEFAULT field")

        for skin, modes in pairs(yaml_data) do
            if skin ~= "DEFAULT" then
                anim.data[skin] = {}

                for mode, cfg in pairs(modes) do
                    local path = string.format("res/images/%s/%s/%s.png", entity_type, skin, mode)
                    local pixels = love.image.newImageData(path)
                    local sw, sh = pixels:getDimensions()

                    local entry = {
                        frames = cfg.frames,
                        speed = cfg.speed or default.speed,
                        offset = cfg.offset or default.offset or 0,
                        w = sw / cfg.frames, -- size of one frame, unscaled
                        h = sh,
                        quads = {},
                    }
                    anim.data[skin][mode] = entry

                    strips[#strips + 1] = { entry = entry, pixels = pixels, w = sw, h = sh }
                end
            end
        end
    end
end

-- 2. place the strips in rows, tallest first
table.sort(strips, function(a, b) return a.h > b.h end)

local atlas_w = ATLAS_WIDTH
for _, s in ipairs(strips) do
    atlas_w = math.max(atlas_w, s.w)
end

local x, y, row_h = 0, 0, 0
for _, s in ipairs(strips) do
    if x + s.w > atlas_w then
        x, y, row_h = 0, y + row_h + PADDING, 0
    end
    s.x, s.y = x, y
    x = x + s.w + PADDING
    row_h = math.max(row_h, s.h)
end
local atlas_h = math.max(1, y + row_h)

local max_size = love.graphics.getSystemLimits().texturesize
assert(atlas_w <= max_size and atlas_h <= max_size,
    string.format("animation atlas %dx%d exceeds GPU limit %d", atlas_w, atlas_h, max_size))

-- 3. build the atlas and the quads
local atlas_pixels = love.image.newImageData(atlas_w, atlas_h)
for _, s in ipairs(strips) do
    atlas_pixels:paste(s.pixels, s.x, s.y, 0, 0, s.w, s.h)
end

anim.atlas = love.graphics.newImage(atlas_pixels)
anim.atlas:setFilter("nearest", "nearest")

for _, s in ipairs(strips) do
    local entry = s.entry
    entry.sprs = anim.atlas -- same field name, so the renderer needs no change
    for i = 1, entry.frames do
        entry.quads[i] = {
            quad = love.graphics.newQuad(
                s.x + (i - 1) * entry.w, s.y,
                entry.w, entry.h,
                atlas_w, atlas_h
            ),
            w = entry.w,
            h = entry.h,
        }
    end
end

function anim.get(skin, mode)
    local modes = anim.data[skin]
    if not modes then
        error(string.format("Skin type \"%s\" doesn't exist (with mode \"%s\")", skin, mode))
    end

    local entry = modes[mode]
    if not entry then
        error(string.format("Mode \"%s\" doesn't exist (for skin type %s)", mode, skin))
    end
    return entry
end

return anim