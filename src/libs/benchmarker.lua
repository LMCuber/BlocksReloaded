local Color = require("src.color")
local fonts = require("src.fonts")
local commons = require("src.libs.commons")
local OD = require("src.libs.od")

local Benchmarker = {}
Benchmarker.__index = Benchmarker

function Benchmarker:new(width)
    local obj = {
        width = width or 100,
        freq = 0.5,
        times = OD.new(),  -- ordered dict: name (key) -> {time, color},
        last_update = love.timer.getTime(),
    }
    setmetatable(obj, Benchmarker)
    return obj
end

function Benchmarker:start(key, color)
    -- print(key)
    if not self.times:get(key) then
        self.times:add(key, {saved = nil, start_time = nil, color = color, refreshed = nil})
    end
    self.times:get(key).start_time = love.timer.getTime()
    self.times:get(key).refreshed = true
end

function Benchmarker:finish(key, p)
    local elapsed = love.timer.getTime() - self.times:get(key).start_time
    if not self.times:get(key).time then
        self.times:get(key).time = elapsed
    else
        self.times:get(key).time = self.times:get(key).time + 0.08 * (elapsed - self.times:get(key).time)
    end

    if p then
        print(commons.round_to(self.times:get(key).time * 1000, 0.001) .. " / " .. 1 / love.timer.getFPS() * 1000 .. " ms")
    end
end

function Benchmarker:draw(percent)
    local percent = percent or false

    local times
    local sum = 0
    local total_w = 0
    -- if self.prev_times == nil or love.timer.getTime() - self.last_update >= 0.2 then
    --     times = self.times
    --     self.prev_times = self.times
    --     self.last_update = love.timer.getTime()
    -- else
    --     times = self.prev_times
    -- end
    times = self.times

    for key, payload in times:entries() do
        if payload.refreshed then
            sum = sum + payload.time
        end
    end

    local xo = 180
    local m = 1
    for key, payload in times:entries() do
        local time, color = payload.time, payload.color

        if not payload.refreshed then goto continue end

        local w = time / sum * self.width
        love.graphics.setColor(color)
        love.graphics.setFont(fonts.orbitron[12])
        love.graphics.rectangle("fill", xo + total_w, 46, w, 20)

        if commons.collidepointmouse(xo + total_w, 46, w, 20) then
            love.graphics.setColor(Color.WHITE)
            local x, y = love.mouse.getPosition()
            love.graphics.setFont(fonts.orbitron[14])
            love.graphics.print(key .. ": " .. time * 1000 .. " ms", x - 20, y + 40)
        end

        total_w = total_w + w
        love.graphics.setColor(Color.WHITE)

        local mils = time * 1000
        local statistic = ""
        if percent then
            -- with respect to the total frame time
            local mspf = 1 / love.timer.getFPS() * 1000  -- milliseconds per frame
            statistic = string.format("%.0f%%", mils / mspf * 100)
        else
            statistic = string.format("%.2f", mils)
        end
        love.graphics.print(statistic, xo + total_w - w / 2 - 12, 46 - 24 * m)

        m = -m

        ::continue::
    end
    love.graphics.setColor(Color.BLACK)
    love.graphics.rectangle("line", xo, 46, self.width, 20)

    love.graphics.setColor(Color.WHITE)

    for key, payload in times:entries() do
        payload.refreshed = false
    end
end

return Benchmarker