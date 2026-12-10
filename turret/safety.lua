-- turret/safety.lua
-- Pure fail-safe safety interlock & fire-enable evaluator for native Create: Radars turrets.
-- Enforces: physical kill-switch, master arm/ROE, radar watchdog timeout (>2s),
-- ammo availability, no-fire zones, and friendly-fire proximity guard.

local Protocol = require("common.protocol")
local Math3d = require("common.math3d")

local M = {}

local function isThreatForRoe(track, roe)
    if track.category == "PLAYER" then
        return not track.trusted
    end
    if roe == Protocol.ROE_MODE.AUTO_ALL then
        return track.category == "MOB"
            or track.category == "HOSTILE"
            or track.category == "CONTRAPTION"
            or track.category == "PROJECTILE"
    end
    return false
end

--- Evaluate whether the turret is cleared to fire under current conditions.
--- @param ctx table {
---   armed: boolean,
---   roe: string,
---   killSwitch: boolean,
---   radarAlive: boolean,
---   ammoCount: number,
---   lowAmmoThreshold: number,
---   tracks: table,           -- normalized tracks from group radar(s)
---   selectedTrackId: string|nil,
---   turretPos: table|nil,
---   maxEngageRange: number|nil,
---   friendlySafeRadius: number,
---   noFireZones: table,
--- }
--- @return table { allowFire, state, holdReason, target, threatCount }
function M.evaluate(ctx)
    local ammoCount = ctx.ammoCount or 0
    local lowAmmo = ctx.lowAmmoThreshold or 16

    -- 1. Physical kill-switch overrides EVERYTHING
    if ctx.killSwitch then
        return {
            allowFire = false,
            state = Protocol.TURRET_STATE.KILL_SWITCH,
            holdReason = "KILL_SWITCH",
            target = nil,
            threatCount = 0,
        }
    end

    -- 2. Software Master Safe / ROE SAFE
    if not ctx.armed or ctx.roe == Protocol.ROE_MODE.SAFE then
        return {
            allowFire = false,
            state = Protocol.TURRET_STATE.HOLD_FIRE,
            holdReason = (not ctx.armed) and "MASTER_SAFE" or "ROE_SAFE",
            target = nil,
            threatCount = 0,
        }
    end

    -- 3. Radar heartbeat watchdog fail-safe (>2s -> immediate hold fire)
    if not ctx.radarAlive then
        return {
            allowFire = false,
            state = Protocol.TURRET_STATE.HOLD_FIRE,
            holdReason = "RADAR_TIMEOUT",
            target = nil,
            threatCount = 0,
        }
    end

    -- 4. Empty ammo check
    if ammoCount <= 0 then
        return {
            allowFire = false,
            state = Protocol.TURRET_STATE.EMPTY,
            holdReason = "NO_AMMO",
            target = nil,
            threatCount = 0,
        }
    end

    -- 5. Partition tracks into trusted players vs. engageable threats
    local trustedPlayers = {}
    local threats = {}
    local selectedThreat = nil

    for _, tr in ipairs(ctx.tracks or {}) do
        if tr.category == "PLAYER" and tr.trusted then
            table.insert(trustedPlayers, tr)
        elseif isThreatForRoe(tr, ctx.roe) then
            local inRange = true
            if ctx.turretPos and ctx.maxEngageRange and tr.pos then
                inRange = Math3d.dist2XZ(ctx.turretPos, tr.pos) <= ctx.maxEngageRange
            end
            if inRange then
                table.insert(threats, tr)
                if ctx.selectedTrackId and tr.id == ctx.selectedTrackId then
                    selectedThreat = tr
                end
            end
        end
    end

    if #threats == 0 then
        local idleState = (ammoCount <= lowAmmo) and Protocol.TURRET_STATE.LOW_AMMO or Protocol.TURRET_STATE.IDLE
        return {
            allowFire = false,
            state = idleState,
            holdReason = "NO_THREATS",
            target = nil,
            threatCount = 0,
        }
    end

    -- Prioritize native selected threat, else TELEPORT intruders, else closest untrusted player/threat
    local primary = selectedThreat
    if not primary then
        table.sort(threats, function(a, b)
            local aTp = (a.entryClass == Protocol.ENTRY_CLASS.TELEPORT and a.category == "PLAYER") and 0 or 1
            local bTp = (b.entryClass == Protocol.ENTRY_CLASS.TELEPORT and b.category == "PLAYER") and 0 or 1
            if aTp ~= bTp then return aTp < bTp end
            local aPl = (a.category == "PLAYER") and 0 or 1
            local bPl = (b.category == "PLAYER") and 0 or 1
            if aPl ~= bPl then return aPl < bPl end
            return (a.dist or 9999) < (b.dist or 9999)
        end)
        primary = threats[1]
    end

    -- 6. No-fire zone check on primary threat
    if primary.pos and ctx.noFireZones then
        local inNoFire, zoneName = Math3d.isInNoFireZone(primary.pos, ctx.noFireZones)
        if inNoFire then
            return {
                allowFire = false,
                state = Protocol.TURRET_STATE.HOLD_FIRE,
                holdReason = "NO_FIRE_ZONE:" .. tostring(zoneName),
                target = primary,
                threatCount = #threats,
            }
        end
    end

    -- 7. Friendly-fire proximity guard
    if primary.pos and #trustedPlayers > 0 then
        local ffNear, who = Math3d.isFriendlyNearTarget(primary.pos, trustedPlayers, ctx.friendlySafeRadius or 12)
        if ffNear then
            return {
                allowFire = false,
                state = Protocol.TURRET_STATE.HOLD_FIRE,
                holdReason = "FRIENDLY_NEAR:" .. tostring(who),
                target = primary,
                threatCount = #threats,
            }
        end
    end

    -- 8. Cleared for native Create: Radars engagement!
    local activeState = (ammoCount <= lowAmmo) and Protocol.TURRET_STATE.LOW_AMMO or Protocol.TURRET_STATE.FIRING
    return {
        allowFire = true,
        state = activeState,
        holdReason = nil,
        target = primary,
        threatCount = #threats,
    }
end

return M
