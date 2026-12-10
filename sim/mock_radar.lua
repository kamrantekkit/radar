-- sim/mock_radar.lua
-- Mock Create: Radars v5.1.3 peripheral backed by sim/world.lua.
-- Update formatTrack() once Stage 0 probe_dump.json confirms exact v5.1.3 field names.

local M = {}

local function formatTrack(e)
    return {
        id = e.id,
        position = { x = e.pos.x, y = e.pos.y, z = e.pos.z },
        velocity = { x = e.vel.x, y = e.vel.y, z = e.vel.z },
        category = e.category,
        entityType = e.entityType,
    }
end

function M.new(world)
    local selectedId = nil

    local p = {}

    function p.getTracks()
        local out = {}
        for _, e in ipairs(world.entities) do
            if world:isRadarVisible(e) then
                table.insert(out, formatTrack(e))
            end
        end
        return out
    end

    function p.getRange()
        return world.maxRange
    end

    function p.getRotation()
        return (world.time * 90) % 360
    end

    function p.isRunning()
        return true
    end

    function p.getSelectedTrack()
        if not selectedId then
            return nil
        end
        for _, e in ipairs(world.entities) do
            if e.id == selectedId and world:isRadarVisible(e) then
                return formatTrack(e)
            end
        end
        return nil
    end

    function p._setSelectedId(id)
        selectedId = id
    end

    return p
end

return M
