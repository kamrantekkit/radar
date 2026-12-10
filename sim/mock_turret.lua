-- sim/mock_turret.lua
-- Mock Create Big Cannons + Create: Radars v5.1.3 turret peripherals matching probe_dump.json:
--   - cbc_cannon_mount
--   - createbigcannons:autocannon_ammo_container (inventory, size 2)
--   - create_radar:network_filterer_block_entity (inventory, size 3)
--   - create_radar:auto_yaw_controller & auto_pitch_controller

local M = {}

function M.new(opts)
    opts = opts or {}
    local pos = opts.pos or { x = 10, y = 72, z = -5 }
    local yaw = 90
    local pitch = 0
    local running = true
    local autoActive = true
    local ammoCount = opts.initialAmmo or 64
    local ammoItem = opts.ammoItem or "createbigcannons:ap_autocannon_round"
    local filterSlots = opts.filterSlots or {
        [1] = { name = "create_radar:ident_filter_item", count = 1 },
        [2] = { name = "create_radar:target_filter_item", count = 1 },
    }
    local fireLog = {}

    -- 1. cbc_cannon_mount
    local mount = {}
    function mount.getX() return pos.x end
    function mount.getY() return pos.y end
    function mount.getZ() return pos.z end
    function mount.getYaw() return yaw end
    function mount.getPitch() return pitch end
    function mount.getDirection() return "east" end
    function mount.isRunning() return running end
    function mount.assemble() running = true end
    function mount.disassemble() running = false end
    function mount.setYaw(deg) yaw = tonumber(deg) or yaw end
    function mount.setPitch(deg) pitch = tonumber(deg) or pitch end
    function mount.fire()
        if not running or ammoCount <= 0 then
            return false
        end
        ammoCount = ammoCount - 1
        table.insert(fireLog, { yaw = yaw, pitch = pitch, ammoRemaining = ammoCount })
        return true
    end
    function mount._getFireLog() return fireLog end

    -- 2. createbigcannons:autocannon_ammo_container (size 2)
    local ammoBox = {}
    function ammoBox.size() return 2 end
    function ammoBox.getItemLimit() return 64 end
    function ammoBox.list()
        if ammoCount <= 0 then return {} end
        local slots = {}
        local rem = ammoCount
        local slot = 1
        while rem > 0 and slot <= 2 do
            local stack = math.min(64, rem)
            slots[slot] = { name = ammoItem, count = stack }
            rem = rem - stack
            slot = slot + 1
        end
        return slots
    end
    function ammoBox.getItemDetail(slot)
        return ammoBox.list()[slot]
    end

    -- 3. create_radar:network_filterer_block_entity (size 3)
    local filterer = {}
    function filterer.size() return 3 end
    function filterer.getItemLimit() return 1 end
    function filterer.list()
        local out = {}
        for k, v in pairs(filterSlots) do
            out[k] = { name = v.name, count = v.count }
        end
        return out
    end
    function filterer.getItemDetail(slot)
        return filterSlots[slot]
    end

    -- 4. create_radar:auto_yaw_controller & auto_pitch_controller
    local autoYaw = {}
    function autoYaw.getAngle() return yaw end
    function autoYaw.setAngle(deg) yaw = tonumber(deg) or yaw end

    local autoPitch = {}
    function autoPitch.getAngle() return pitch end
    function autoPitch.setAngle(deg) pitch = tonumber(deg) or pitch end
    function autoPitch.stopAuto() autoActive = false end
    function autoPitch._isAutoActive() return autoActive end

    return {
        mount = mount,
        ammoBox = ammoBox,
        filterer = filterer,
        autoYaw = autoYaw,
        autoPitch = autoPitch,
    }
end

return M
