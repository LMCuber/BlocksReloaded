---@diagnostic disable: duplicate-set-field
local Vec2 = require("src.libs.vec2")
local Benchmarker = require("src.libs.benchmarker")
local engine = require("src.libs.engine")
local comp = require("src.components")
local shaders = require("src.shaders")
local world = require("src.world")
local systems = require("src.systems")
local config = require("src.config")
local Color = require("src.color")
local commons = require("src.libs.commons")
local fonts = require("src.fonts")
local palettes = require("src.palettes")
local menu = require("src.menu")

---------------------------------------------------------------------

_G.bench = Benchmarker:new(200)
_G.debug_info = {}
local sg = systems._singletons
local state = engine.state

---------------------------------------------------------------------
local e = engine.ecs.create()
engine.ecs.add(e,
    comp.Transform:new(
    Vec2:new(400, 400),
    Vec2:new(0, 0),
    1.2)
)
engine.ecs.add(e, comp.Sprite:from_path("res/images/player_animations/dexter/run.png"))
engine.ecs.add(e, comp.Hitbox:new(52, 80))
engine.ecs.add(e, comp.CameraAnchor:new(6))
engine.ecs.add(e, comp.Controllable:new())
engine.ecs.add(e, comp.Inventory:new({"torch", "supertorch", "anvil"}, {10, 10, 3}, true))
world:attach_entity(e, 400, 400)

-- engine.ecs.create_entity(
--     0, 0,
--     comp.Transform:new(
--         Vec2:new(400, 400),
--         Vec2:new(0, 0),
--         1.2
--     ),
--     comp.Sprite:from_path("res/images/player_animations/dexter/run.png"),
--     comp.Hitbox:new(52, 80),  -- static hitbox
--     comp.CameraAnchor:new(6),  -- camera follows its position
--     comp.Controllable:new(),  -- can move using keyboard,
--     comp.Inventory:new({"torch", "supertorch", "anvil"}, {10, 10, 3}, true)  -- inventory to place blocks
-- )

local current_menu = nil

---------------------------------------------------------------------

function love.load()
    local deep_scale = 1
    _G.canvas = {
        main = love.graphics.newCanvas(love.graphics.getWidth(), love.graphics.getHeight()),  -- penultimate canvas before blitting onto main window
        deep = love.graphics.newCanvas(love.graphics.getWidth() / deep_scale, love.graphics.getHeight() / deep_scale),  -- canvas to be used with a depth field,
        pre_lighting = love.graphics.newCanvas(love.graphics.getWidth(), love.graphics.getHeight()),  -- when this canvas gets blitted onto next canvas, indermediately: lighting happens
    }
    canvas.deep:setFilter("nearest")

    local icon = love.image.newImageData("res/images/visuals/windows_icon.png")
    love.window.setIcon(icon)
    love.window.setVSync(config.cb.vsync)

    -- love.profiler = require("src.libs.profile")
    -- love.profiler.start()

    palettes:send(shaders.palette, palettes.list[config.cm.palette_index])
end

local imgui_area = {0, 0, 160, HEIGHT}
love.frame = 0

function love.update(dt)
    -- frame updates
    _G.debug_info = {}
    _G.dt = dt

    -- profiling
    -- love.frame = love.frame + 1
    -- if love.frame % 100 == 0 or true then
    --     love.report = love.profiler.report(20)
    --     love.profiler.reset()
    -- end


    engine.preupdate()

    world:update(dt, sg.scroll)

    systems.singletons.process(imgui_area)

    -- other systems that don't just take world.processed_chunks as argument
    if config.cb.physics then
        bench:start("physics", Color.LIGHT_GRAY)
        systems.physics.process(world)
        bench:finish("physics", false)
    end

    -- update the UI elements
    if state.get(menu.state) ~= menu.state.NONE then
        menu.current:update(dt, sg)
    end

    -- update the editing system
    if state.get(menu.state) == menu.state.NONE then
        systems.editing.process(world)
    end

    -- misc system updates
    systems.controllable.process(world)
    systems.process_misc_update_systems(world)
end

---------------------------------------------------------------------

function love.draw()
    -- =================================================================
    -- SETUP
    -- =================================================================
    love.graphics.setCanvas(canvas.pre_lighting)
    love.graphics.setShader(nil)
    love.graphics.setColor({0.14, 0.12, 0.24})
    love.graphics.rectangle("fill", 0, 0, WIDTH, HEIGHT)

    -- =================================================================
    -- 2D CAMERA STARTED!
    -- =================================================================
    love.graphics.push()

    systems.camera.process(world)
    world:draw(sg.scroll)

    -- render chunk border rectangles (visual)
    if config.cb.borders then
        for _, chunk in ipairs(world.processed_chunks) do
            love.graphics.setColor(Color.CYAN)
            local blit_x = chunk.x * CW * BS
            local blit_y = chunk.y * CH * BS
            love.graphics.rectangle("line", blit_x, blit_y, CW * BS, CH * BS)
            love.graphics.setFont(fonts.orbitron[20])
            love.graphics.print(chunk.x .. ", " .. chunk.y, blit_x + CW * BS / 2, blit_y + CH * BS / 2)
        end
    end
    love.graphics.setCanvas(canvas.deep)
    love.graphics.setColor(Color.WHITE)

    systems.late_rects.process()

    love.graphics.pop()
    -- =================================================================
    -- 2D CAMERA ENDED!
    -- =================================================================
    systems.process_misc_draw_systems(world.processed_chunks)

    -- =================================================================
    -- LIGHTMAP -> canvas.main
    -- =================================================================
    if config.cb.lighting then
        love.graphics.setCanvas(canvas.main)
        local shader
        if config.cb.chiaroscuro then
            shader = config.cb.lighting and shaders.lighting or nil
        else
            shader = config.cb.palette and shaders.palette or nil
        end
        love.graphics.setShader(shader)
        world:prepare_lighting_shader(sg.scroll)  -- sends data to shader including: light texture, offsets
    end
    love.graphics.setCanvas(canvas.main)
    love.graphics.draw(canvas.pre_lighting, 0, 0)
    love.graphics.setCanvas(nil)
    love.graphics.setShader(nil)

    -- =================================================================
    -- canvas.main RENDERING -> MAIN WINDOW
    -- =================================================================
    love.graphics.setCanvas(nil)
    if config.cb.chiaroscuro then
        shader = config.cb.palette and shaders.palette or nil
    else
        shader = config.cb.lighting and shaders.lighting or nil
    end
    love.graphics.setShader(shader)
    -- bench:start("palette", Color.PINK)
    love.graphics.draw(canvas.main, 0, 0)
    -- bench:finish("palette")
    love.graphics.setShader(nil)

    -- =================================================================
    -- 3D MODEL > canvas.deep -> MAIN WINDOW
    -- =================================================================
    -- render the current menu
    if state.get(menu.state) ~= menu.state.NONE then
        menu.current:draw()
        if menu.current.draw_model ~= nil then
            menu.current:draw_model()
        end
    end
    love.graphics.setCanvas(nil)

    -- =================================================================
    -- UI RENDERING
    -- =================================================================
    love.graphics.setCanvas(nil)
    bench:draw()
    systems.imgui.process(imgui_area)
    systems.inventory_ui.process(world)

    if sg.keys["escape"].clicked and not sg.keys["escape"].consumed then
        love.event.quit()
    end

    -- =================================================================
    -- POSTCONDITIONS
    -- =================================================================
    assert(love.graphics.getCanvas() == nil, "the final blit must be onto the global canvas")
end