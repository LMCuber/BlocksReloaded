---@diagnostic disable: need-check-nil
local engine = require("src.libs.engine")
local ecs = engine.ecs
local commons = require("src.libs.commons")
local Vec2 = require("src.libs.vec2")
--
local comp = require("src.components")
local animlib = require("src.animation")
local Color = require("src.color")
local fonts = require("src.fonts")
local blocks = require("src.blocks")
local imgui = require("src.libs.imgui")
local config = require("src.config")
local palettes = require("src.palettes")
local shaders = require("src.shaders")
local menu = require("src.menu")

_G.Button = {
    LEFT = 1,
    RIGHT = 2,
    MIDDLE = 3,
    MOUSE_4 = 4,
    MOUSE_5 = 5,
}
ecs.singletons.joystick = require("src.joystick")
local joystick = ecs.singletons.joystick

-- =================================================================
-- buttons: down, clicked, released, consumed (defualt_key_data)
-- keys:    defualt_key_data
-- wheels:  x, y, buffer_x, buffer_y, consumed
-- =================================================================
local function default_key_data()
    -- return entirely composed of off states
    return {down = false, _was_down = false, clicked = false, released = false, consumed = false}
end

local systems = {
    -- singleton object
    _singletons = {
        fake_scroll = Vec2:new(0, 0),
        scroll = Vec2:new(0, 0),
        mouse = {x = 0, y = 0},
        mouse_rel = {x = 0, y = 0, buffer_x = 0, buffer_y = 0},
        buttons = {
            [Button.LEFT]    = default_key_data(),
            [Button.RIGHT]   = default_key_data(),
            [Button.MIDDLE]  = default_key_data(),
            [Button.MOUSE_4] = default_key_data(),
            [Button.MOUSE_5] = default_key_data(),
        },
        raw_buttons = {
            [Button.LEFT]    = default_key_data(),
            [Button.RIGHT]   = default_key_data(),
            [Button.MIDDLE]  = default_key_data(),
            [Button.MOUSE_4] = default_key_data(),
            [Button.MOUSE_5] = default_key_data(),
        },
        keys = {},  -- will be populated a few lines below
        wheels = {x = 0, y = 0, buffer_x = 0, buffer_y = 0, consumed = false},
        late_rects = {},
        dead_zone = nil
    },

    -- update step systems
    _misc_update = {
        relocate = {},
        timer = {}
    },
    singletons = {},
    physics = {},
    editing = {},

    -- draw step systems
    _misc_draw = {
    },
    render = {},
    imgui = {},
    camera = {},
    controllable = {},
    late_rects = {},
    inventory_ui = {},

}
local sg = systems._singletons

function love.mousemoved(_, _, dx, dy, _)
    sg.mouse_rel.buffer_x = dx
    sg.mouse_rel.buffer_y = dy
end

function love.wheelmoved(x, y)
    sg.wheels.buffer_x = x
    sg.wheels.buffer_y = y
end

-- populate the keys in the map
local alphabet = "abcdefghijklmnopqrstuvwxyz"
for i = 1, #alphabet do
    local char = alphabet:sub(i, i)
    sg.keys[char] = default_key_data()
end
local specials = {"escape", "return", "tab"}
for i = 1, #specials do
    local char = specials[i]
    sg.keys[char] = default_key_data()
end

-------------------------------------------------

function systems.process_misc_update_systems(world)
    for _, system in pairs(systems._misc_update) do
        system.process(world)
    end
end

function systems.process_misc_draw_systems(chunks)
    do return end

    for _, system in pairs(systems._misc_draw) do
        system.process(world)
    end
end

-------------------------------------------------

function systems._misc_update.timer.process(world)
    do return end

    for _, entry in ipairs(ecs.get_components(chunks, comp.Timer)) do
        local ent_id, cx, cy, tim = commons.unpack(entry)

        if love.timer.getTime() - tim.last >= tim.duration then
            ecs.delete_entity(ent_id, cx, cy)
        end
    end
end

function systems.imgui.process(imgui_area)
    imgui.begin("Settings", commons.unpack(imgui_area))

    imgui.setNextFont(fonts.orbitron)
    imgui.label("FPS: " .. love.timer.getFPS())
    for debug_type, debug_value in pairs(_G.debug_info) do
        imgui.label(debug_type .. ": " .. debug_value)
    end

    imgui.hbar()

    -- create an imgui checkbox per config item
    for name, _ in pairs(config.cb) do
        if not ({vsync = 0})[name] then
            imgui.checkbox(name, config.cb, name)
        end
    end

    -- checkboxes that need execution on click
    if imgui.checkbox("VSync", config.cb, "vsync") then
        love.window.setVSync(config.cb.vsync)
    end

    -- options
    if imgui.combo(palettes.list, config.cm, "palette_index") then
        palettes:send(shaders.palette, palettes.list[config.cm.palette_index])
    end

    imgui.end_()
end

function systems.render.process(world)
    local chunks = world.processed_chunks
    local num_rendered = 0
    local num_updated = 0

    for c = 1, #chunks do
        local ci = chunks[c]
        local ents = world.data[ci.x][ci.y].ents

        for e = 1, #ents do
            local e_id = ents[e]
            local tr = ecs.comps.Transform[e_id]
            local spr = ecs.comps.Sprite[e_id]

            if not tr or not spr then goto continue end

            local has_anim = false
            local img_w, img_h, anim_data, quad

            if spr.has_anim then
                anim_data = animlib.get(spr.anim_skin, spr.anim_mode)
                -- animate the sprite
                spr.anim = spr.anim + anim_data.speed * _G.dt
                if spr.anim > anim_data.frames + 1 then
                    spr.anim = 1
                end
                quad = anim_data.quads[math.floor(spr.anim)]
                _, _, img_w, img_h = quad:getViewport()
                img_w = img_w * S
                img_h = img_h * S
                has_anim = true
            else
                img_w, img_h = spr.img:getDimensions()
                -- don't forget to multiply pixel sizes by the scale factor!!
                img_w, img_h = img_w * S, img_h * S
            end

            -- chunk text
            love.graphics.setColor(Color.ORANGE)

            -- rendering location
            -- local hitbox = ecs.try_component(ent_id, comp.Hitbox)
            local hitbox = ecs.comps.Hitbox[e_id]
            if hitbox then
                -- important check. we can't rely on race conditions between system updates
                if hitbox.is_dynamic then
                    goto continue
                end

                -- center the image to the center of the hitbox
                local draw_x = math.floor(tr.pos.x - (img_w - hitbox.w) / 2)
                local draw_y = math.floor(tr.pos.y - (img_h - hitbox.h) / 2) + (has_anim and anim_data.offset or 0)
                local vp_x = draw_x - sg.scroll.x
                local vp_y = draw_y - sg.scroll.y

                -- check if the image is even on the viewport
                if (vp_x + img_w < 0 or vp_x > WIDTH or vp_y + img_h < 0 or vp_y > HEIGHT) then
                    goto norender
                end

                -- render the image
                love.graphics.setColor(1, 1, 1)

                -- animation needs different render parameters
                if has_anim then
                    -- render portion of animation given quad offset
                    love.graphics.draw(
                        anim_data.sprs,
                        quad,
                        draw_x + (tr.direc == -1 and img_w or 0),
                        draw_y, 0,
                        (tr.direc == -1 and -1 or 1) * S,
                        S
                    )
                else
                    -- no animation; render simple image
                    love.graphics.draw(
                        spr.img,
                        draw_x + (tr.direc == -1 and img_w or 0),
                        draw_y, 0,
                        (tr.direc == -1 and -1 or 1) * S,
                        S
                    )
                end

                if config.cb.hitboxes then
                    -- hitbox
                    love.graphics.setColor(Color.ORANGE)
                    love.graphics.rectangle("line", tr.pos.x, tr.pos.y, hitbox.w, hitbox.h)
                    love.graphics.setFont(fonts.orbitron[12])
                    love.graphics.print(hitbox.w .. "x" .. hitbox.h, tr.pos.x, tr.pos.y - 20)

                    -- image render location rectangle
                    love.graphics.setColor(Color.LIME)
                    love.graphics.rectangle("line", draw_x, draw_y, img_w, img_h)
                    love.graphics.setFont(fonts.orbitron[12])
                    love.graphics.print(img_w .. "x" .. img_h, tr.pos.x, tr.pos.y - 40)

                    -- chunk
                    love.graphics.setFont(fonts.orbitron[12])
                    love.graphics.setColor(Color.CYAN)
                    love.graphics.print(ci.x .. ", " .. ci.y, tr.pos.x, tr.pos.y - 60)

                    -- other debug information
                    -- local ctrl = ecs.try_component(ent_id, comp.Controllable)
                    -- if ctrl then
                    --     if ctrl.grounded then
                    --         love.graphics.setColor(Color.ORANGE)
                    --     end
                    -- end
                    love.graphics.setColor(Color.WHITE)
                end
            else 
            error("Transform + Render also needs Hitbox") 
            end

            num_rendered = num_rendered + 1

            ::norender::
            num_updated = num_updated + 1

            ::continue::
        end
    end

    return num_rendered, num_updated
end

function systems.physics.process(world)
    local debug_rects = {}

    local chunks = world.processed_chunks
    for c = 1, #chunks do
        local ci = chunks[c]
        local ents = world.data[ci.x][ci.y].ents

        for e = 1, #ents do
            local e_id = ents[e]
            local tr = ecs.comps.Transform[e_id]
            local spr = ecs.comps.Sprite[e_id]
            local hitbox = ecs.comps.Hitbox[e_id]

            if not tr or not spr or not hitbox then goto continue end

            if hitbox.is_dynamic then
                local anim_data = animlib.get(spr.anim_skin, spr.anim_mode)
                local _, _, w, h = anim_data.quads[math.floor(spr.anim)]:getViewport()
                hitbox.w, hitbox.h = w * S, h * S
                hitbox.is_dynamic = false
            end

            -- --- Y-COLLISION ---
            tr.vel.y = tr.vel.y + tr.gravity * _G.dt
            tr.pos.y = tr.pos.y + tr.vel.y * _G.dt

            -- calculate tile boundaries
            local min_tx = math.floor(tr.pos.x / BS)
            local max_tx = math.floor((tr.pos.x + hitbox.w - 1) / BS)
            local min_ty = math.floor(tr.pos.y / BS)
            local max_ty = math.floor((tr.pos.y + hitbox.h - 1) / BS)

            for ty = min_ty, max_ty do
                for tx = min_tx, max_tx do
                    local tile_id = world:abs_pos_to_tile(tx, ty)
                    local name = blocks.name[tile_id]

                    if name and nbwand(name, BF.WALKABLE) then
                        local bx, by = tx * BS, ty * BS

                        if hitbox:aabb(tr.pos.x, tr.pos.y, blocks.HITBOX, bx, by) then
                            table.insert(sg.late_rects, {bx, by, BS, BS, Color.PURPLE})
                            if tr.vel.y > 0 then
                                tr.pos.y = by - hitbox.h
                            else
                                tr.pos.y = by + BS
                            end
                            tr.vel.y = 0
                        end
                    end
                end
            end

            -- --- X-COLLISION ---
            tr.pos.x = tr.pos.x + tr.vel.x * _G.dt

            -- (recalculate tile boundaries)
            min_tx = math.floor(tr.pos.x / BS)
            max_tx = math.floor((tr.pos.x + hitbox.w - 1) / BS)
            min_ty = math.floor(tr.pos.y / BS)
            max_ty = math.floor((tr.pos.y + hitbox.h - 1) / BS)

            for ty = min_ty, max_ty do
                for tx = min_tx, max_tx do
                    local tile_id = world:abs_pos_to_tile(tx, ty)
                    local name = blocks.name[tile_id]

                    if name and nbwand(name, BF.WALKABLE) then
                        local bx, by = tx * BS, ty * BS
                        if hitbox:aabb(tr.pos.x, tr.pos.y, blocks.HITBOX, bx, by) then
                            table.insert(sg.late_rects, {bx, by, BS, BS, Color.PURPLE})
                            if tr.vel.x > 0 then
                                tr.pos.x = bx - hitbox.w
                            else
                                tr.pos.x = bx + BS
                            end
                        end
                    end
                end
            end

            ::continue::
        end
    end

    return debug_rects
end

function systems.camera.process(world)
    local chunks = world.processed_chunks
    for c = 1, #chunks do
        local ci = chunks[c]
        local ents = world.data[ci.x][ci.y].ents

        for e = 1, #ents do
            local e_id = ents[e]
            local cam = ecs.comps.CameraAnchor[e_id]
            local tr = ecs.comps.Transform[e_id]

            if not cam or not tr then goto continue end

            sg.fake_scroll.x = sg.fake_scroll.x + (tr.pos.x - sg.fake_scroll.x - WIDTH / 2 + 15) * cam.speed * dt
            sg.fake_scroll.y = sg.fake_scroll.y + (tr.pos.y - sg.fake_scroll.y - HEIGHT / 2 + 15) * cam.speed * dt

            sg.scroll.x = math.floor(sg.fake_scroll.x)
            sg.scroll.y = math.floor(sg.fake_scroll.y)
            love.graphics.translate(-sg.scroll.x, -sg.scroll.y)

            ::continue::
        end
    end
end

function systems.controllable.process(world)
    local chunks = world.processed_chunks
    for c = 1, #chunks do
        local ci = chunks[c]
        local ents = world.data[ci.x][ci.y].ents

        for e = 1, #ents do
            local e_id = ents[e]
            local ctrl = ecs.comps.Controllable[e_id]
            local tr = ecs.comps.Transform[e_id]
            local spr = ecs.comps.Sprite[e_id]

            if not ctrl or not tr or not spr then goto continue end

            -- flags
            local jump = false

            -- check if entity is grounded, if so, check if there has been a jump input buffer
            local prev_grounded = ctrl.grounded
            ctrl.grounded = false

            local hitbox = ecs.comps.Hitbox[e_id]
            if hitbox then
                local probe_ty = math.floor((tr.pos.y + hitbox.h + 1) / BS)
                for ptx = math.floor(tr.pos.x / BS), math.floor((tr.pos.x + hitbox.w - 1) / BS) do
                    local block_id = world:abs_pos_to_tile(ptx, probe_ty)
                    local name  = blocks.name[block_id]
                    if name and nbwand(name, BF.WALKABLE) then
                        ctrl.grounded = true
                        -- check if there was a jump buffer
                        if ctrl.jump_buffered ~= nil and love.timer.getTime() - ctrl.jump_buffered <= ctrl.jump_buffer then
                            jump = true
                            ctrl.jump_buffered = nil
                        end
                        break
                    end
                end
            end

            -- the entity came off the ground (since it was grounded in the near past but not according to current calculations)
            if prev_grounded and not ctrl.grounded then
                ctrl.coyote_timer = love.timer.getTime()
            end

            -- controlling movement with keyboard
            if sg.keys["a"].down or sg.keys["d"].down or joystick.axis_any("HOR") then
                if ctrl.grounded then
                    spr.anim_mode = "run"
                end
            else
                if ctrl.grounded then
                    spr.anim_mode = "idle"
                end
                tr.vel.x = 0
            end

            if sg.keys["a"].down or joystick.axis_left("HOR") then
                tr.vel.x = -310
                tr.direc = -1
            elseif sg.keys["d"].down or joystick.axis_right("HOR") then
                tr.vel.x = 310
                tr.direc = 1
            end

            -- jumping with keyboard
            if (sg.keys["w"].clicked or joystick.is_clicked("bottom")) then
                if true or ctrl.grounded or (ctrl.coyote_timer ~= nil and love.timer.getTime() - ctrl.coyote_timer <= ctrl.coyote_time) then
                    jump = true
                elseif ctrl.coyote_timer ~= nil and love.timer.getTime() - ctrl.coyote_timer <= ctrl.coyote_time then
                    jump = true
                    ctrl.coyote_timer = nil
                else
                    ctrl.jump_buffered = love.timer.getTime()
                end
            end

            -- cutting jump short
            if (sg.keys["w"].released) then
                if tr.vel.y < 0 then
                    tr.vel.y = tr.vel.y * 0.6
                end
            end

            -- resolve the flags
            if jump then
                tr.vel.y = -850
                spr.anim_mode = "jump"
            end

            ::continue::
        end
    end
end

function systems.inventory_ui.process(world)
    local chunks = world.processed_chunks

    local inv_batch = love.graphics.newSpriteBatch(blocks.sprs, 64)
    local anchor_x = 600
    local anchor_y = 50
    local x = anchor_x
    local y = anchor_y
    local lw = 1  -- line width

    for c = 1, #chunks do
        local ci = chunks[c]
        local ents = world.data[ci.x][ci.y].ents

        for e = 1, #ents do
            local e_id = ents[e]
            local inv = ecs.comps.Inventory[e_id]

            if not inv then goto continue end
            
            if inv.render then
                -- render background
                love.graphics.setColor(Color.NAVY)
                love.graphics.rectangle("fill", x - lw, y - lw, #inv.items * (BS + lw) + lw, BS + lw * 2)
                love.graphics.setColor(Color.WHITE)

                -- render the individual blocks
                for i = 1, #inv.items do
                    local tile = inv.items[i]
                    local id = blocks.id[tile]
                    inv_batch:add(blocks.quads[id], x, y, 0, S, S)

                    -- increment
                    x = x + BS + lw
                end

                -- highlight selected item
                love.graphics.setColor(Color.WHITE)
                love.graphics.setLineWidth(1)
                love.graphics.rectangle("line", anchor_x + (inv.index - 1) * BS, y - lw, BS + lw * 2, BS + lw * 2)
                love.graphics.setLineWidth(1)

                -- react to mouse wheel input if is controllable
                local ctrl = ecs.comps.Controllable[e_id]
                if ctrl then
                    local inc = sg.wheels.y
                    inv.index = inv.index + inc
                    inv.index = math.max(math.min(inv.index, #inv.items), 1)
                end
            end

            ::continue::
        end
    end

    love.graphics.draw(inv_batch)
end

function systems.editing.process(world)
    local Intent = comp.Intent

    -- !!! controllable + inventory *semantically* means that the entity can edit (might be subject to change)
    local chunks = world.processed_chunks
    for c = 1, #chunks do
        local ci = chunks[c]
        local ents = world.data[ci.x][ci.y].ents

        for e = 1, #ents do
            local e_id = ents[e]
            local inv = ecs.comps.Inventory[e_id]
            local ctrl = ecs.comps.Controllable[e_id]

            if not inv or not inv then goto continue end

            -- get the mouse position and current hovering block
            local mx, my = sg.mouse.x, sg.mouse.y
            local cx, cy, rx, ry = world:mouse_to_timbre(mx, my, sg.scroll)
            local current = blocks.name[world:get(cx, cy, rx, ry)]

            -- visual block hover rectanglem
            local rect_x = (cx * CW + rx - 1) * BS  -- bc 1-based indexing
            local rect_y = (cy * CH + ry - 1) * BS
            table.insert(sg.late_rects, {rect_x, rect_y, BS, BS, Color.ORANGE})

            -- check right click causing some 'interaction'
            if sg.buttons[Button.RIGHT].clicked then
                if bwand(current, BF.MENU) then
                    if current == "anvil" then
                        engine.state.set_next(menu.state, menu.state.ANVIL)
                    end
                end
            end

            -- check which action is triggered by clicking mouse
            if sg.buttons[Button.LEFT].clicked and not sg.buttons[Button.LEFT].consumed then
                if current == nil or bwand(current, BF.EMPTY) then
                    ctrl.intent = Intent.PLACE
                else
                    ctrl.intent = Intent.BREAK
                end
                sg.buttons[Button.LEFT].consumed = true
            end

            -- diminish intent
            if sg.buttons[Button.LEFT].released then
                ctrl.intent = Intent.NONE
            end

            -- RIGHT MOUSE TESTING
            if false and sg.buttons[Button.RIGHT].clicked and not sg.buttons[Button.LEFT].consumed then
                local tr = ecs.try_component(ent_id, comp.Transform)
                local hitbox = ecs.try_component(ent_id, comp.Hitbox)

                -- mouse_(x/y) are the in-game coordinates of the mouse
                local mouse_x = mx + sg.scroll.x
                local mouse_y = my + sg.scroll.y

                local dy = mouse_y - tr.pos.y
                local dx = mouse_x - tr.pos.x

                local angle_range = math.pi / 3
                for ao = -10, 10 do
                    local angle = commons.atan2(dy, dx) + (ao / 20 * angle_range)
                    local m = 1000
                    local xvel = math.cos(angle) * m
                    local yvel = math.sin(angle) * m

                    ecs.create_entity(
                        cx, cy,
                        comp.Transform:new(
                            Vec2:new(tr.pos.x + hitbox.w / 2 - 6, tr.pos.y + hitbox.h / 2 - 6),
                            Vec2:new(xvel, yvel),
                            0.2
                        ),
                        comp.Sprite:from_path("res/images/bullet.png", false),
                        comp.Hitbox:new(12, 12),
                        comp.Timer:new(1)
                    )
                end

                sg.buttons[Button.LEFT].consumed = true
            end

            if sg.buttons[Button.LEFT].down then
                if ctrl.intent == Intent.PLACE then
                    if current == nil or bwand(current, BF.EMPTY) then
                        world:place(cx, cy, rx, ry, inv.items[inv.index])
                    end
                elseif ctrl.intent == Intent.BREAK then
                    world:break_(cx, cy, rx, ry)
                end
            end

            ::continue::
        end
    end
end

-- If there is an event, the buffer gets set to 1 before this function is called.
-- `process` uses the buffer value as current, BUT erases it (so next iteration uses an empty buffer as their current value)
-- must be called FIRST in main loop
function systems.singletons.process(dead_zone)
    -- get mouse position
    local _x, _y = love.mouse.getPosition()
    sg.mouse = {x = _x, y = _y}

    -- all deadzone-limited buttons (and unconsumed the buttons)
    if sg.dead_zone == nil or not commons.collidepointmouse(commons.unpack(sg.dead_zone)) then
        for button_id, state in pairs(sg.buttons) do
            state.consumed = false
            local is_down = love.mouse.isDown(button_id)  -- e.g. 1 or 3
            state.clicked = is_down and not state.down
            state.released = not is_down and state.down
            state._was_down = state.down
            state.down = is_down
        end
    end

    -- all buttons bypassing the dead zone (raw buttons)
    for button_id, state in pairs(sg.raw_buttons) do
        state.consumed = false
        local is_down = love.mouse.isDown(button_id)  -- e.g. 1 or 3
        state.clicked = is_down and not state.down
        state.released = not is_down and state.down
        state._was_down = state.down
        state.down = is_down
    end

    -- update all keyboard input
    for key, state in pairs(sg.keys) do
        state.consumed = false
        local is_down = love.keyboard.isDown(key)
        state.clicked = is_down and not state.down
        state.released = not is_down and state.down
        state._was_down = state.down
        state.down = is_down
    end

    -- joystick BUTTON input
    for btn_id, state in pairs(joystick.buttons) do
        state.consumed = false
        local is_down = joystick.current:isDown(btn_id)
        state.clicked = is_down and not state.down
        state.released = not is_down and state.down
        state._was_down = state.down
        state.down = is_down
    end

    -- joystick AXIS input
    for axis_id, _ in pairs(joystick.axes) do
        joystick.axes[axis_id] = joystick.current:getAxis(axis_id)
    end

    -- reset all previous frame's dead zones
    sg.dead_zone = dead_zone

    -- update relative movements using the aforementioned buffer system
    sg.wheels.x = sg.wheels.buffer_x
    sg.wheels.y = sg.wheels.buffer_y
    sg.wheels.buffer_x = 0
    sg.wheels.buffer_y = 0
    sg.mouse_rel.x = sg.mouse_rel.buffer_x
    sg.mouse_rel.y = sg.mouse_rel.buffer_y
    sg.mouse_rel.buffer_x = 0
    sg.mouse_rel.buffer_y = 0
end

function systems.late_rects.process()
    do return end

    -- draw all the late rects to the screen
    if config.cb.hitboxes then
        for _, rect in ipairs(sg.late_rects) do
            love.graphics.setColor(rect[5])
            love.graphics.rectangle("line", rect[1], rect[2], rect[3], rect[4])
        end
    end

    love.graphics.setColor(Color.WHITE)

    -- clear the late rects
    sg.late_rects = {}
end

local relocates = {}
function systems._misc_update.relocate.process(world)
    local chunks = world.processed_chunks
    local n = 0


    if sg.buttons[Button.LEFT].clicked then
        local mx, my = love.mouse.getPosition()
        local px = mx + sg.scroll.x
        local py = my + sg.scroll.y

        local e = engine.ecs.create()
        engine.ecs.add(e,
            comp.Transform:new(
            Vec2:new(px, py),
            Vec2:new(0, 0),
            1.2)
        )
        engine.ecs.add(e, comp.Sprite:from_path("res/images/player_animations/dexter/run.png"))
        engine.ecs.add(e, comp.Hitbox:new(52, 80))
        world:attach_entity(e, px, py)
    end


    for c = 1, #chunks do
        local ci = chunks[c]
        local ents = world.data[ci.x][ci.y].ents

        for e = 1, #ents do
            local e_id = ents[e]

            -- because can delete (relocate) entity from list while iterating,
            -- which doesn't get reflected in the #ents. We index into nil for
            -- the next iteration
            -- TODO: actually fix the problem
            if e_id == nil then goto continue end

            local tr = ecs.comps.Transform[e_id]

            local perc_x = ((tr.pos.x / BS) - (ci.x * CW)) / CW
            local perc_y = ((tr.pos.y / BS) - (ci.y * CH)) / CH
            if perc_x < 0 or perc_x >= 1 or perc_y < 0 or perc_y >= 1 then
                local new_cx, new_cy = world:relocate_entity(e_id, ci.x, ci.y, tr.pos.x, tr.pos.y)
                -- print("relocated", e_id, "from", ci.x, ci.y, "to", new_cx, new_cy)
                n = n + 1
            end

            ::continue::
        end
    end
end

return systems