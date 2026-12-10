-- turret/hardware.lua
-- Hardware abstraction wrapper for verified Create: Radars v5.1.3 & Create Big Cannons peripherals:
--   - cbc_cannon_mount (position, yaw, pitch, isRunning)
--   - createbigcannons:autocannon_ammo_container (inventory, size 2)
--   - create_radar:network_filterer_block_entity (inventory, size 3, optional ROE filter swap)
--   - create_radar:auto_yaw_controller & create_radar:auto_pitch_controller (stopAuto)
--   - redstone_relay or local redstone (kill-switch input + Fire Controller enable output)

local M = {}

local function wrapByNameOrType(configuredName, targetType)
    if not peripheral then return nil, nil end
    if configuredName and configuredName ~= "" and peripheral.isPresent(configuredName) then
        return peripheral.wrap(configuredName), configuredName
    end
    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.hasType(name, targetType) then
            return peripheral.wrap(name), name
        end
    end
    return nil, nil
end

local function wrapAllByType(targetType)
    local out = {}
    if not peripheral then return out end
    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.hasType(name, targetType) then
            local p = peripheral.wrap(name)
            if p then
                table.insert(out, { name = name, api = p })
            end
        end
    end
    return out
end

function M.new(cfg, injected)
    cfg = cfg or {}
    local self = {
        cfg = cfg,
        injected = injected, -- optional mock peripherals table for CraftOS-PC tests
        lastAppliedRoe = nil,
    }

    function self:discover()
        if self.injected then
            return self.injected
        end
        local mount, mountName = wrapByNameOrType(cfg.mountPeripheral, "cbc_cannon_mount")
        local autoYaw = wrapByNameOrType(cfg.yawPeripheral, "create_radar:auto_yaw_controller")
        local autoPitch = wrapByNameOrType(cfg.pitchPeripheral, "create_radar:auto_pitch_controller")
        local filterer, filtererName = wrapByNameOrType(cfg.filtererPeripheral, "create_radar:network_filterer_block_entity")
        local relay = wrapByNameOrType(cfg.relayPeripheral, "redstone_relay")
        local radarMon = wrapByNameOrType(cfg.monitorPeripheral, "create_radar:monitor")

        local ammoBoxes = {}
        if cfg.ammoPeripheral and cfg.ammoPeripheral ~= "" and peripheral.isPresent(cfg.ammoPeripheral) then
            local p = peripheral.wrap(cfg.ammoPeripheral)
            if p then table.insert(ammoBoxes, { name = cfg.ammoPeripheral, api = p }) end
        else
            ammoBoxes = wrapAllByType("createbigcannons:autocannon_ammo_container")
        end

        return {
            mount = mount,
            mountName = mountName,
            autoYaw = autoYaw,
            autoPitch = autoPitch,
            filterer = filterer,
            filtererName = filtererName,
            relay = relay,
            radarMon = radarMon,
            ammoBoxes = ammoBoxes,
        }
    end

    --- Read live turret telemetry (position, yaw/pitch, running, ammo, selectedTrackId).
    function self:readTelemetry(hw)
        hw = hw or self:discover()
        local pos = cfg.pos
        local yaw = 0
        local pitch = 0
        local running = false

        if hw.mount then
            local okX, mx = pcall(hw.mount.getX)
            local okY, my = pcall(hw.mount.getY)
            local okZ, mz = pcall(hw.mount.getZ)
            if okX and okY and okZ and type(mx) == "number" then
                pos = { x = mx, y = my, z = mz }
            end
            local okYaw, myaw = pcall(hw.mount.getYaw)
            if okYaw and type(myaw) == "number" then yaw = myaw end
            local okPitch, mpitch = pcall(hw.mount.getPitch)
            if okPitch and type(mpitch) == "number" then pitch = mpitch end
            local okRun, mrun = pcall(hw.mount.isRunning)
            if okRun then running = (mrun == true) end
        else
            if hw.autoYaw then
                local ok, a = pcall(hw.autoYaw.getAngle)
                if ok and type(a) == "number" then yaw = a end
            end
            if hw.autoPitch then
                local ok, a = pcall(hw.autoPitch.getAngle)
                if ok and type(a) == "number" then pitch = a end
            end
        end

        -- Count ammo across all attached autocannon_ammo_container / inventory blocks
        local ammoCount = 0
        local ammoMax = 0
        local ammoItem = nil
        for _, box in ipairs(hw.ammoBoxes or {}) do
            local okSz, sz = pcall(box.api.size)
            if okSz and type(sz) == "number" then
                ammoMax = ammoMax + (sz * 64)
            end
            local okList, items = pcall(box.api.list)
            if okList and type(items) == "table" then
                for _, item in pairs(items) do
                    if type(item) == "table" and type(item.count) == "number" then
                        ammoCount = ammoCount + item.count
                        if not ammoItem then
                            ammoItem = item.name
                        end
                    end
                end
            end
        end
        if ammoMax == 0 then
            ammoMax = cfg.ammoMax or 128
        end

        -- Optional local Create: Radars monitor selectedTrackId
        local selectedTrackId = nil
        if hw.radarMon and hw.radarMon.getSelectedTrackId then
            local okSel, sel = pcall(hw.radarMon.getSelectedTrackId)
            if okSel and type(sel) == "string" and sel ~= "" then
                selectedTrackId = sel
            end
        end

        return {
            pos = pos,
            yaw = yaw,
            pitch = pitch,
            running = running,
            ammoCount = ammoCount,
            ammoMax = ammoMax,
            ammoItem = ammoItem,
            selectedTrackId = selectedTrackId,
            hasMount = hw.mount ~= nil,
            hasAmmoBox = #(hw.ammoBoxes or {}) > 0,
            hasFilterer = hw.filterer ~= nil,
        }
    end

    --- Read physical kill-switch input (from redstone_relay or local computer side).
    function self:readKillSwitch(hw)
        hw = hw or self:discover()
        local side = cfg.killSwitchSide
        if not side or side == "" then
            return false
        end
        local active = false
        if hw.relay and cfg.killSwitchUseRelay ~= false then
            local ok, val = pcall(hw.relay.getInput, side)
            if ok then active = (val == true) end
        elseif rs then
            local ok, val = pcall(rs.getInput, side)
            if ok then active = (val == true) end
        end
        if cfg.invertKillSwitch then
            return not active
        end
        return active
    end

    --- Apply fire-enable redstone output and optional auto_pitch stopAuto() on hold-fire.
    function self:applyFireControl(allowFire, hw)
        hw = hw or self:discover()
        local signal = allowFire == true
        if cfg.invertFireSignal then
            signal = not signal
        end

        local side = cfg.fireOutputSide
        if side and side ~= "" then
            if hw.relay and cfg.fireUseRelay ~= false then
                pcall(hw.relay.setOutput, side, signal)
            elseif rs then
                pcall(rs.setOutput, side, signal)
            end
        end

        if (not allowFire) and cfg.stopAutoOnHold ~= false and hw.autoPitch and hw.autoPitch.stopAuto then
            pcall(hw.autoPitch.stopAuto)
        end
    end

    --- Optional ROE filter-slot swap using create_radar:network_filterer_block_entity (size 3)
    --- and an adjacent filter storage chest (`cfg.filterChest`).
    function self:applyRoeFilter(roe, hw)
        if self.lastAppliedRoe == roe then
            return true
        end
        hw = hw or self:discover()
        if not hw.filterer or not cfg.filterChest or type(cfg.roeFilterSlots) ~= "table" then
            self.lastAppliedRoe = roe
            return false
        end

        local targetSlot = cfg.filtererTargetSlot or 2
        local chestName = cfg.filterChest
        local desiredChestSlot = cfg.roeFilterSlots[roe]

        -- Return any currently installed filter item in targetSlot back to the chest
        pcall(hw.filterer.pushItems, chestName, targetSlot, 1)

        -- If this ROE mode has a configured filter item in the chest, pull it into targetSlot
        if desiredChestSlot then
            pcall(hw.filterer.pullItems, chestName, desiredChestSlot, 1, targetSlot)
        end

        self.lastAppliedRoe = roe
        return true
    end

    return self
end

return M
