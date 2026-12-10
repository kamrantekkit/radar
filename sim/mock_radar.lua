-- sim/mock_radar.lua
-- Mock `create_radar:monitor` peripheral matching verified Create: Radars v5.1.3 probe_dump.json.

local M = {}

local function formatTrack(e, scannedTime)
    return {
        id = e.id,
        entityType = e.entityType,
        category = e.category,
        position = { x = e.pos.x, y = e.pos.y, z = e.pos.z },
        velocity = { x = e.vel.x, y = e.vel.y, z = e.vel.z },
        scannedTime = scannedTime,
    }
end

function M.new(world)
    local selectedId = nil
    local p = {}

    function p.getTracks()
        local out = {}
        local tick = world:getTick()
        for _, e in ipairs(world.entities) do
            if world:isRadarVisible(e) then
                table.insert(out, formatTrack(e, tick))
            end
        end
        return out
    end

    function p.getSelectedTrackId()
        return selectedId
    end

    function p.getSelectedTrack()
        if not selectedId then
            return {}
        end
        local tick = world:getTick()
        for _, e in ipairs(world.entities) do
            if e.id == selectedId and world:isRadarVisible(e) then
                return formatTrack(e, tick)
            end
        end
        return {}
    end

    function p._setSelectedId(id)
        selectedId = id
    end

    return p
end

return M
