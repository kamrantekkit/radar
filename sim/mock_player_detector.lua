-- sim/mock_player_detector.lua
-- Mock Advanced Peripherals 1.21 `player_detector` matching verified probe_dump.json.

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
            if e.category == "PLAYER" and e.name and world:isActive(e) then
                table.insert(names, e.name)
            end
        end
        return names
    end

    function p.getPlayersInRange(range)
        local r = tonumber(range) or 64
        local names = {}
        for _, e in ipairs(world.entities) do
            if e.category == "PLAYER" and e.name and world:isActive(e) then
                if dist3(e.pos, origin) <= r then
                    table.insert(names, e.name)
                end
            end
        end
        return names
    end

    function p.getPlayerPos(username)
        for _, e in ipairs(world.entities) do
            if e.category == "PLAYER" and e.name == username and world:isActive(e) then
                return {
                    uuid = e.id,
                    name = e.name,
                    x = e.pos.x,
                    y = e.pos.y,
                    z = e.pos.z,
                    yaw = 0,
                    pitch = 0,
                    eyeHeight = 1.62,
                    health = e.health or 20,
                    maxHealth = e.maxHealth or 20,
                    airSupply = 300,
                    dimension = "minecraft:overworld",
                    respawnDimension = "minecraft:overworld",
                    respawnAngle = 0,
                }
            end
        end
        return nil
    end

    return p
end

return M
