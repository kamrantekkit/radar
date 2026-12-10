-- moc/lockdown.lua
-- Base Lockdown Controller using CC: Tweaked 1.21 native `redstone_relay` (or local redstone).
-- Drives alarm sirens/lights and Create blast doors on interior TELEPORT detection or manual trigger.

local M = {}

function M.new(cfg, injectedRelay)
    cfg = cfg or {}
    local self = {
        relayPeripheral = cfg.lockdownRelay or "",
        sirenSide = cfg.sirenSide or "top",
        doorSide = cfg.doorSide or "bottom",
        invertDoorSignal = cfg.invertDoorSignal == true,
        autoOnTeleport = cfg.autoLockdownOnTeleport ~= false,
        useRelay = cfg.lockdownUseRelay ~= false,
        injected = injectedRelay,
        active = false,
        reason = nil,
    }

    function self:getRelay()
        if self.injected then return self.injected end
        if not peripheral then return nil end
        if self.relayPeripheral ~= "" and peripheral.isPresent(self.relayPeripheral) then
            return peripheral.wrap(self.relayPeripheral)
        end
        for _, name in ipairs(peripheral.getNames()) do
            if peripheral.hasType(name, "redstone_relay") then
                return peripheral.wrap(name)
            end
        end
        return nil
    end

    local function writeRedstone(relay, side, val)
        if not side or side == "" then return end
        if relay and self.useRelay then
            pcall(relay.setOutput, side, val)
        elseif rs then
            pcall(rs.setOutput, side, val)
        end
    end

    function self:apply()
        local relay = self:getRelay()
        local sirenVal = self.active == true
        local doorVal = self.active == true
        if self.invertDoorSignal then
            doorVal = not doorVal
        end
        writeRedstone(relay, self.sirenSide, sirenVal)
        writeRedstone(relay, self.doorSide, doorVal)
    end

    function self:set(enabled, reason)
        self.active = (enabled == true)
        self.reason = self.active and (reason or "MANUAL") or nil
        self:apply()
        return self.active
    end

    function self:toggle()
        return self:set(not self.active, "MANUAL")
    end

    function self:onEntryEvent(entry)
        if not self.autoOnTeleport or not entry then
            return false
        end
        if (not entry.handoff) and (not entry.trusted) and entry.entryClass == "TELEPORT" then
            self:set(true, "TELEPORT:" .. tostring(entry.name or "Unknown"))
            return true
        end
        return false
    end

    -- Start with lockdown cleared (doors open, sirens off)
    self:apply()
    return self
end

return M
