-- sim/mock_turret.lua
-- Mock Turret Controller + Ammo Inventory peripheral for local CraftOS-PC testing.

local M = {}

function M.new(opts)
    opts = opts or {}
    local yaw = 0
    local pitch = 0
    local target = nil
    local ammoCount = opts.initialAmmo or 64
    local ammoItem = opts.ammoItem or "createbigcannons:ap_autocannon_round"
    local fireLog = {}

    local turret = {}

    function turret.setYaw(deg)
        yaw = tonumber(deg) or yaw
    end

    function turret.setPitch(deg)
        pitch = tonumber(deg) or pitch
    end

    function turret.setTarget(x, y, z)
        target = { x = x, y = y, z = z }
    end

    function turret.getYaw()
        return yaw
    end

    function turret.getPitch()
        return pitch
    end

    function turret.fire()
        if ammoCount <= 0 then
            return false, "EMPTY"
        end
        ammoCount = ammoCount - 1
        table.insert(fireLog, {
            yaw = yaw,
            pitch = pitch,
            target = target,
            ammoRemaining = ammoCount,
        })
        return true
    end

    function turret.getInfo()
        return {
            yaw = yaw,
            pitch = pitch,
            ammo = ammoCount,
            shotsFired = #fireLog,
        }
    end

    function turret._getFireLog()
        return fireLog
    end

    -- Standard CC: Tweaked inventory peripheral mock for ammo storage
    local ammoBox = {}

    function ammoBox.size()
        return 27
    end

    function ammoBox.list()
        if ammoCount <= 0 then
            return {}
        end
        local slots = {}
        local rem = ammoCount
        local slot = 1
        while rem > 0 and slot <= 27 do
            local stack = math.min(64, rem)
            slots[slot] = { name = ammoItem, count = stack }
            rem = rem - stack
            slot = slot + 1
        end
        return slots
    end

    function ammoBox.getItemDetail(slot)
        local items = ammoBox.list()
        return items[slot]
    end

    return turret, ammoBox
end

return M
