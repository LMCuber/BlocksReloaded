local OD = require("src.libs.od")

local config = {
    cb = {  -- CheckBoxes
        hitboxes = false,
        borders = false,
        palette = true,
        lighting = false,
        physics = true,
        entities = true,
        blocks = true,
        vsync = true,
        chiaroscuro = true,
    },
    -- cb = OD.new(),
    cm = {  -- CoMboboxes
        palette_index = 2,
    },
}
-- config.add("hitboxes", false)
-- config.add("borders", false)
-- config.add("palette", true)
-- config.add("lighting", false)
-- config.add("physics", true)
-- config.add("entities", true)
-- config.add("blocks", true)
-- config.add("vsync", true)
-- config.add("chiaroscuro", true)

return config