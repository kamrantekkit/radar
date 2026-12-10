-- sim/test_stage3.lua
-- Unit & hardware-wrapper tests for Stage 3 turret/ (safety interlocks + hardware telemetry).

if package and fs and fs.exists("/repo/turret/safety.lua") then
    package.path = "/repo/?.lua;/repo/?/init.lua;" .. package.path
end

local Protocol = require("common.protocol")
local MockTurret = require("sim.mock_turret")
local Safety = require("turret.safety")
local Hardware = require("turret.hardware")

local function assertTrue(cond, msg)
    if not cond then
        error("STAGE 3 ASSERTION FAILED: " .. tostring(msg), 2)
    end
end

local function makeBaseCtx(overrides)
    local ctx = {
        armed = true,
        roe = Protocol.ROE_MODE.AUTO_PLAYERS,
        killSwitch = false,
        radarAlive = true,
        ammoCount = 64,
        lowAmmoThreshold = 16,
        tracks = {
            {
                id = "u-trusted",
                name = "kamrantekkit",
                category = "PLAYER",
                trusted = true,
                pos = { x = 0, y = 64, z = 0 },
                dist = 0,
            },
            {
                id = "u-bandit-walk",
                name = "Bandit_Walk",
                category = "PLAYER",
                trusted = false,
                entryClass = Protocol.ENTRY_CLASS.PERIMETER,
                pos = { x = 60, y = 64, z = 0 },
                dist = 60,
            },
            {
                id = "u-bandit-tp",
                name = "Bandit_TP",
                category = "PLAYER",
                trusted = false,
                entryClass = Protocol.ENTRY_CLASS.TELEPORT,
                pos = { x = 80, y = 64, z = 0 },
                dist = 80,
            },
            {
                id = "u-mob",
                name = "phantom",
                category = "MOB",
                trusted = false,
                pos = { x = 40, y = 90, z = 0 },
                dist = 40,
            },
        },
        turretPos = { x = 10, y = 72, z = -5 },
        maxEngageRange = 160,
        friendlySafeRadius = 12,
        noFireZones = {
            { name = "MOC_Room", type = "box", min = { x = -15, y = 60, z = -15 }, max = { x = 15, y = 80, z = 15 } },
        },
    }
    for k, v in pairs(overrides or {}) do
        ctx[k] = v
    end
    return ctx
end

local function testSafetyInterlocks()
    print("  [1/2] Testing turret/safety.lua interlocks ...")

    -- 1. Physical kill-switch overrides everything
    local r1 = Safety.evaluate(makeBaseCtx({ killSwitch = true }))
    assertTrue(not r1.allowFire and r1.state == Protocol.TURRET_STATE.KILL_SWITCH,
        "Kill-switch must force KILL_SWITCH hold-fire")

    -- 2. Master safe / ROE SAFE
    local r2 = Safety.evaluate(makeBaseCtx({ armed = false }))
    assertTrue(not r2.allowFire and r2.holdReason == "MASTER_SAFE", "Unarmed must hold fire")
    local r2b = Safety.evaluate(makeBaseCtx({ roe = Protocol.ROE_MODE.SAFE }))
    assertTrue(not r2b.allowFire and r2b.holdReason == "ROE_SAFE", "ROE SAFE must hold fire")

    -- 3. Radar heartbeat watchdog timeout
    local r3 = Safety.evaluate(makeBaseCtx({ radarAlive = false }))
    assertTrue(not r3.allowFire and r3.holdReason == "RADAR_TIMEOUT", "Radar timeout must hold fire")

    -- 4. Empty ammo vs low ammo
    local r4 = Safety.evaluate(makeBaseCtx({ ammoCount = 0 }))
    assertTrue(not r4.allowFire and r4.state == Protocol.TURRET_STATE.EMPTY, "Zero ammo must report EMPTY")
    local r4b = Safety.evaluate(makeBaseCtx({ ammoCount = 8 }))
    assertTrue(r4b.allowFire and r4b.state == Protocol.TURRET_STATE.LOW_AMMO,
        "Low ammo should still allow fire with LOW_AMMO state")

    -- 5. Active engagement prioritizes TELEPORT intruder over closer PERIMETER walker
    local r5 = Safety.evaluate(makeBaseCtx())
    assertTrue(r5.allowFire and r5.state == Protocol.TURRET_STATE.FIRING, "Should fire at untrusted player")
    assertTrue(r5.target and r5.target.name == "Bandit_TP",
        "Should prioritize TELEPORT intruder, got " .. tostring(r5.target and r5.target.name))

    -- 6. Mobs ignored under AUTO_PLAYERS, engaged under AUTO_ALL
    local mobOnly = {
        { id = "u-mob", name = "phantom", category = "MOB", trusted = false, pos = { x = 40, y = 90, z = 0 }, dist = 40 },
    }
    local r6a = Safety.evaluate(makeBaseCtx({ tracks = mobOnly, roe = Protocol.ROE_MODE.AUTO_PLAYERS }))
    assertTrue(not r6a.allowFire and r6a.state == Protocol.TURRET_STATE.IDLE, "AUTO_PLAYERS must ignore mobs")
    local r6b = Safety.evaluate(makeBaseCtx({ tracks = mobOnly, roe = Protocol.ROE_MODE.AUTO_ALL }))
    assertTrue(r6b.allowFire and r6b.target.name == "phantom", "AUTO_ALL must engage mobs")

    -- 7. No-fire zone check
    local inZoneTracks = {
        { id = "u-intruder", name = "Intruder", category = "PLAYER", trusted = false, pos = { x = 5, y = 65, z = 5 }, dist = 7 },
    }
    local r7 = Safety.evaluate(makeBaseCtx({ tracks = inZoneTracks }))
    assertTrue(not r7.allowFire and r7.holdReason == "NO_FIRE_ZONE:MOC_Room",
        "No-fire zone must block engagement, got " .. tostring(r7.holdReason))

    -- 8. Friendly-fire proximity guard
    local ffTracks = {
        { id = "u-trusted", name = "kamrantekkit", category = "PLAYER", trusted = true, pos = { x = 50, y = 64, z = 0 }, dist = 50 },
        { id = "u-enemy", name = "Bandit", category = "PLAYER", trusted = false, pos = { x = 56, y = 64, z = 0 }, dist = 56 },
    }
    local r8 = Safety.evaluate(makeBaseCtx({ tracks = ffTracks }))
    assertTrue(not r8.allowFire and r8.holdReason == "FRIENDLY_NEAR:kamrantekkit",
        "Friendly near target must hold fire, got " .. tostring(r8.holdReason))
end

local function testHardwareWrapper()
    print("  [2/2] Testing turret/hardware.lua wrapper ...")
    local mock = MockTurret.new({
        pos = { x = 10, y = 72, z = -5 },
        initialAmmo = 80,
    })

    -- Mock redstone_relay
    local relayOutputs = {}
    local relayInputs = { left = false }
    local mockRelay = {
        setOutput = function(side, val) relayOutputs[side] = val end,
        getInput = function(side) return relayInputs[side] == true end,
    }

    local hw = Hardware.new({
        fireOutputSide = "front",
        fireUseRelay = true,
        killSwitchSide = "left",
        killSwitchUseRelay = true,
        stopAutoOnHold = true,
    }, {
        mount = mock.mount,
        ammoBoxes = { { name = "ammo_0", api = mock.ammoBox } },
        filterer = mock.filterer,
        autoYaw = mock.autoYaw,
        autoPitch = mock.autoPitch,
        relay = mockRelay,
    })

    local telem = hw:readTelemetry()
    assertTrue(telem.pos and telem.pos.x == 10 and telem.pos.y == 72 and telem.pos.z == -5,
        "Mount auto-coords mismatch")
    assertTrue(telem.ammoCount == 80 and telem.ammoMax == 128,
        string.format("Ammo telemetry mismatch: %d/%d", telem.ammoCount, telem.ammoMax))
    assertTrue(telem.running == true, "Mount running mismatch")

    -- Test kill-switch via relay
    assertTrue(not hw:readKillSwitch(), "Kill-switch should be false initially")
    relayInputs.left = true
    assertTrue(hw:readKillSwitch(), "Kill-switch should read true when relay input is high")

    -- Test fire-enable output + stopAuto on hold-fire
    hw:applyFireControl(true)
    assertTrue(relayOutputs.front == true, "Fire output should be true when cleared")
    assertTrue(mock.autoPitch._isAutoActive(), "stopAuto should not be called while firing")

    hw:applyFireControl(false)
    assertTrue(relayOutputs.front == false, "Fire output should be false on hold-fire")
    assertTrue(not mock.autoPitch._isAutoActive(), "stopAuto must be called on hold-fire")
end

print("=== Running Stage 3 (turret/) Tests ===")
testSafetyInterlocks()
testHardwareWrapper()
print("=== ALL STAGE 3 TESTS PASSED! ===")
