-- turret/startup.lua
-- Stage 3: Native Create: Radars Turret Wrapper, Safety Interlocks & Telemetry Node.
-- Create: Radars handles 20 TPS aiming/ballistics natively; this node enforces per-groupId
-- safety interlocks (kill-switch, watchdog, friendly-fire, no-fire zones), ROE filter control,
-- and broadcasts live weapon/ammo telemetry (TURRET_STATUS) to the MOC.

local Protocol = require("common.protocol")
local Config = require("common.config")
local Net = require("common.net")
local Safety = require("turret.safety")
local Hardware = require("turret.hardware")

local CONFIG_PATH = "turret_config.json"

local DEFAULT_CONFIG = {
    netKey = "", -- optional local override (blank = use .net_secret.json)
    groupId = "main_base",
    turretId = nil, -- defaults to "turret_<computerId>"
    label = "Turret Battery 1",
    pos = nil,      -- auto-populated from cbc_cannon_mount.getX/Y/Z()
    pollInterval = 0.2,
    watchdogMs = 2000,
    maxEngageRange = 160,
    friendlySafeRadius = 12,
    lowAmmoThreshold = 16,
    ammoMax = 128,
    stopAutoOnHold = true,

    -- Redstone wiring (redstone_relay preferred on 1.21, falls back to local rs)
    fireOutputSide = "front",
    fireUseRelay = true,
    invertFireSignal = false,
    killSwitchSide = "left",
    killSwitchUseRelay = false,
    invertKillSwitch = false,

    -- Optional explicit peripheral names (auto-discovered if empty)
    mountPeripheral = "",
    ammoPeripheral = "",
    filtererPeripheral = "",
    relayPeripheral = "",
    monitorPeripheral = "",

    -- Optional ROE filter-item swapping via network_filterer_block_entity + chest
    filterChest = nil,
    filtererTargetSlot = 2,
    roeFilterSlots = {},

    -- Default fail-safe startup state
    armed = false,
    roe = Protocol.ROE_MODE.SAFE,
    noFireZones = {},
}

local function drawStatus(cfg, state, telem, evalRes, radarAlive, modems)
    term.clear()
    term.setCursorPos(1, 1)
    print(string.format("=== TURRET WRAPPER: %s (%s) ===", cfg.label, cfg.groupId))
    print(string.format("ID: %s | Modems: %d | Radar: %s",
        cfg.turretId, #modems, radarAlive and "OK" or "TIMEOUT"))
    print(string.format("Mode: %s | Armed: %s | State: %s",
        tostring(state.roe), state.armed and "YES" or "NO", tostring(evalRes.state)))
    if evalRes.holdReason then
        print("Hold Reason: " .. tostring(evalRes.holdReason))
    end
    print("----------------------------------------")
    if telem.pos then
        print(string.format("Pos: (%.0f, %.0f, %.0f) | Yaw: %.1f Pitch: %.1f",
            telem.pos.x, telem.pos.y, telem.pos.z, telem.yaw, telem.pitch))
    else
        print(string.format("Pos: (unknown) | Yaw: %.1f Pitch: %.1f", telem.yaw, telem.pitch))
    end
    print(string.format("Ammo: %d / %d (%s)",
        telem.ammoCount, telem.ammoMax, tostring(telem.ammoItem or "none")))
    if evalRes.target then
        print(string.format("Priority Threat: %s [%s] dist=%.0f",
            tostring(evalRes.target.name),
            tostring(evalRes.target.entryClass or "?"),
            evalRes.target.dist or 0))
    else
        print("Priority Threat: (none)")
    end
end

local function main()
    local cfg = Config.loadOrCreate(CONFIG_PATH, DEFAULT_CONFIG)
    if not cfg.turretId or cfg.turretId == "" then
        cfg.turretId = "turret_" .. tostring(os.getComputerID())
    end

    local modems = Net.openAllModems()
    Net.configureSecret(cfg.netKey)
    local hw = Hardware.new(cfg)
    local radarWatchdog = Net.Watchdog.new(cfg.watchdogMs or 2000)

    local state = {
        armed = cfg.armed == true,
        roe = cfg.roe or Protocol.ROE_MODE.SAFE,
        tracksByRadar = {}, -- radarId -> tracks array
        selectedTrackId = nil,
    }

    -- Fail-safe on startup: always hold fire until first valid evaluation
    hw:applyFireControl(false)

    local function getMergedGroupTracks()
        local byId = {}
        local list = {}
        local nowMs = os.epoch("utc")
        for radarId, tracks in pairs(state.tracksByRadar) do
            if radarWatchdog:isAlive(radarId, nowMs) then
                for _, tr in ipairs(tracks) do
                    if tr.id and not byId[tr.id] then
                        byId[tr.id] = tr
                        table.insert(list, tr)
                    end
                end
            end
        end
        return list
    end

    local function networkLoop()
        while true do
            local senderId, pkt = Net.receive(1)
            if pkt then
                if pkt.type == Protocol.MSG.PING then
                    Net.send(senderId, Protocol.makePong(pkt.seq))
                elseif pkt.type == Protocol.MSG.RADAR_FRAME then
                    local d = pkt.data
                    if d.groupId == cfg.groupId then
                        local rid = d.radarId or tostring(senderId)
                        radarWatchdog:touch(rid, os.epoch("utc"))
                        state.tracksByRadar[rid] = d.tracks or {}
                        if d.meta and d.meta.selectedTrackId then
                            state.selectedTrackId = d.meta.selectedTrackId
                        end
                    end
                elseif pkt.type == Protocol.MSG.MOC_CMD then
                    local d = pkt.data
                    local scopeOk = (not d.groupId or d.groupId == cfg.groupId)
                        and (not d.targetId or d.targetId == cfg.turretId or d.targetId == os.getComputerID())
                    if scopeOk then
                        if d.cmd == Protocol.CMD.EMERGENCY_STOP then
                            state.armed = false
                            state.roe = Protocol.ROE_MODE.SAFE
                            hw:applyFireControl(false)
                        elseif d.cmd == Protocol.CMD.MASTER_ARM then
                            state.armed = (d.args.armed == true)
                            if not state.armed then
                                hw:applyFireControl(false)
                            end
                        elseif d.cmd == Protocol.CMD.SET_ROE and d.args.roe then
                            state.roe = d.args.roe
                            if state.roe == Protocol.ROE_MODE.SAFE then
                                hw:applyFireControl(false)
                            end
                        elseif d.cmd == Protocol.CMD.LOCK_TARGET then
                            state.selectedTrackId = d.args.trackId -- nil clears manual priority lock
                        end
                        cfg.armed = state.armed
                        cfg.roe = state.roe
                        Config.save(CONFIG_PATH, cfg)
                    end
                end
            end
        end
    end

    local function controlLoop()
        while true do
            local discovered = hw:discover()
            local telem = hw:readTelemetry(discovered)
            local killSwitch = hw:readKillSwitch(discovered)
            local nowMs = os.epoch("utc")
            local radarAlive = radarWatchdog:isAnyAlive(nowMs)
            local tracks = getMergedGroupTracks()

            local evalRes = Safety.evaluate({
                armed = state.armed,
                roe = state.roe,
                killSwitch = killSwitch,
                radarAlive = radarAlive,
                ammoCount = telem.ammoCount,
                lowAmmoThreshold = cfg.lowAmmoThreshold,
                tracks = tracks,
                selectedTrackId = telem.selectedTrackId or state.selectedTrackId,
                turretPos = telem.pos,
                maxEngageRange = cfg.maxEngageRange,
                friendlySafeRadius = cfg.friendlySafeRadius,
                noFireZones = cfg.noFireZones,
            })

            hw:applyRoeFilter(state.roe, discovered)
            hw:applyFireControl(evalRes.allowFire, discovered)

            Net.broadcast(Protocol.makeTurretStatus({
                turretId = cfg.turretId,
                groupId = cfg.groupId,
                label = cfg.label,
                pos = telem.pos,
                state = evalRes.state,
                roe = state.roe,
                armed = state.armed,
                killSwitch = killSwitch,
                yaw = telem.yaw,
                pitch = telem.pitch,
                running = telem.running,
                selectedTrackId = evalRes.target and evalRes.target.id or telem.selectedTrackId,
                ammoCount = telem.ammoCount,
                ammoMax = telem.ammoMax,
                ammoItem = telem.ammoItem,
                holdReason = evalRes.holdReason,
            }))

            drawStatus(cfg, state, telem, evalRes, radarAlive, modems)
            sleep(cfg.pollInterval or 0.2)
        end
    end

    -- Ensure turret is immediately safed if program terminates or errors
    local ok, err = pcall(parallel.waitForAny, networkLoop, controlLoop)
    hw:applyFireControl(false)
    if not ok then
        error(err)
    end
end

main()
