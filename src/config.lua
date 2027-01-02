local OD = require("src.libs.od")

local config = {
    cb = OD.new(),  -- checks
    cm = OD.new(),  -- combos
}
config.cb:add("hitboxes", false)
config.cb:add("borders", false)
config.cb:add("palette", false)
config.cb:add("lighting", false)
config.cb:add("physics", true)
config.cb:add("entities", true)
config.cb:add("blocks", true)
config.cb:add("vsync", false)
config.cb:add("chiaroscuro", false)

config.cm:add("palette_index", 2)

config.width, config.height = love.graphics.getDimensions()

return config