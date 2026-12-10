-- sim/mock_player_detector.lua
-- Mock Advanced Peripherals 1.21 `player_detector` backed by sim/world.lua.

local M = {}

local function dist3(a, b)
    local dx = a.x - b.x
    local dy = a.y - b.y
    local dz = a.z - b.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

function M.new(world, detectorPos)
    local origin = detectorPos or world.radarPos
    local p = {}

    function p.getOnlinePlayers()
        local names = {}
        for _, e in ipairs(world.entities) do
            if e.category == "player" and e.name and world:isActive(e) then
                table.insert(names, e.name)
            end
        end
        return names
    end

    function p.getPlayersInRange(range)
        local r = tonumber(range) or 64
        local names = {}
        for _, e in ipairs(world.entities) do
            if e.category == "player" and e.name and world:isActive(e) then
                if dist3(e.pos, origin) <= r then
                    table.insert(names, e.name)
                end
            end
        end
        return names
    end

    function p.getPlayerPos(username)
        for _, e in ipairs(world.entities) do
            if e.category == "player" and e.name == username and world:isActive(e) then
                return {
                    x = e.pos.x,
                    y = e.pos.y,
                    z = e.pos.z,
                    dimension = "minecraft:overworld",
                    eyeHeight = 1.62,
                }
            end
        end
        return nil
    end

    return p
end

return M
