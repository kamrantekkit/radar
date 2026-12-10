-- sim/run_sim.lua
-- Stage 0 verification runner for CraftOS-PC (works interactively or --headless).
-- Verified against real probe_dump.json peripheral types & schemas.

-- Allow running from either `/` or a read-only mount at `/repo`
if fs and fs.exists("/repo/sim/world.lua") then
    package.path = "/repo/?.lua;/repo/?/init.lua;" .. package.path
end

local World = require("sim.world")
local MockRadar = require("sim.mock_radar")
local MockPlayerDetector = require("sim.mock_player_detector")
local MockTurret = require("sim.mock_turret")

local function dist3(a, b)
    local dx = a.x - b.x
    local dy = a.y - b.y
    local dz = a.z - b.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function assertTrue(cond, msg)
    if not cond then
        error("ASSERTION FAILED: " .. tostring(msg), 2)
    end
end

local function runScenarioTest()
    print("=== [1/2] Running Verified-Schema World & Peripherals Test ===")
    local world = World.createDefaultScenario()
    local monitor = MockRadar.new(world)
    local detector = MockPlayerDetector.new(world)
    local t = MockTurret.new({ initialAmmo = 64 })

    local seen = {}
    local sawDropout = false
    local sawTeleport = false
    local sawPerimeter = false
    local sawPortal = false
    local filteredItems = 0
    local uuidMatchedPlayers = {}

    for _ = 0, 14 do
        -- Build UUID -> player lookup from player_detector (verified exact UUID fusion!)
        local playerByUuid = {}
        for _, pname in ipairs(detector.getPlayersInRange(200)) do
            local pinfo = detector.getPlayerPos(pname)
            if pinfo and pinfo.uuid then
                playerByUuid[pinfo.uuid] = pinfo
            end
        end

        local tracks = monitor.getTracks()
        local activeIds = {}

        for _, tr in ipairs(tracks) do
            assertTrue(type(tr.scannedTime) == "number", "Track missing scannedTime")
            if tr.category == "ITEM" then
                filteredItems = filteredItems + 1
            else
                activeIds[tr.id] = true
                local pinfo = playerByUuid[tr.id]
                if pinfo then
                    uuidMatchedPlayers[pinfo.name] = pinfo.health
                end
                if not seen[tr.id] then
                    local d = dist3(tr.position, world.radarPos)
                    local class = "TELEPORT"
                    if d >= (world.maxRange - 15) then
                        class = "PERIMETER"
                        sawPerimeter = true
                    else
                        for _, portal in ipairs(world.knownPortals) do
                            if dist3(tr.position, portal.pos) <= portal.radius then
                                class = "PORTAL"
                                sawPortal = true
                                break
                            end
                        end
                        if class == "TELEPORT" and world.time > 0 then
                            sawTeleport = true
                        end
                    end
                    seen[tr.id] = true
                    print(string.format("  t=%.1fs NEW %-14s cat=%-6s dist=%5.1f class=%s",
                        world.time, (pinfo and pinfo.name or tr.entityType), tr.category, d, class))
                end
            end
        end

        if world.time >= 3.0 and world.time < 3.5 and not activeIds["11111111-2222-4333-8444-555555555501"] then
            sawDropout = true
        end

        world:step(0.5)
    end

    assertTrue(filteredItems > 0, "Expected ITEM clutter to be filtered")
    assertTrue(uuidMatchedPlayers["kamrantekkit"] == 20, "Expected exact UUID match for kamrantekkit")
    assertTrue(uuidMatchedPlayers["Bandit_TP"] == 20, "Expected exact UUID match for Bandit_TP")
    assertTrue(sawPerimeter, "Expected perimeter entry detection")
    assertTrue(sawPortal, "Expected portal entry detection")
    assertTrue(sawTeleport, "Expected interior teleport detection")
    assertTrue(sawDropout, "Expected simulated radar dropout window")

    -- Test turret wrapper peripherals (cbc_cannon_mount, ammo container, filterer, auto_pitch)
    assertTrue(t.mount.getX() == 10 and t.mount.getY() == 72, "Mount world coordinates mismatch")
    assertTrue(t.ammoBox.size() == 2, "Autocannon ammo container size should be 2")
    assertTrue(t.filterer.size() == 3, "Network filterer size should be 3")
    local fired = t.mount.fire()
    assertTrue(fired, "Mount should fire with ammo available")
    assertTrue(t.ammoBox.list()[1].count == 63, "Ammo count should decrement 64 -> 63")
    t.autoPitch.stopAuto()
    assertTrue(not t.autoPitch._isAutoActive(), "stopAuto() should disable auto pitch")

    print("  UUID fusion, item filtering, entry classes, and native turret telemetry: OK")
    print("=== Scenario Test PASSED ===\n")
end

local function runProbeSmokeTest()
    print("=== [2/2] Running tools/probe.lua Smoke Test ===")
    local world = World.createDefaultScenario()
    world:step(5.0)

    local monitor = MockRadar.new(world)
    local detector = MockPlayerDetector.new(world)
    local t = MockTurret.new({ initialAmmo = 64 })

    local mockDevices = {
        ["create_radar:monitor_0"] = { types = { "create_radar:monitor" }, api = monitor },
        ["player_detector_0"] = { types = { "player_detector" }, api = detector },
        ["cbc_cannon_mount_0"] = { types = { "cbc_cannon_mount" }, api = t.mount },
        ["createbigcannons:autocannon_ammo_container_0"] = {
            types = { "createbigcannons:autocannon_ammo_container", "inventory" },
            api = t.ammoBox,
        },
        ["create_radar:network_filterer_block_entity_0"] = {
            types = { "create_radar:network_filterer_block_entity", "inventory" },
            api = t.filterer,
        },
        ["create_radar:auto_yaw_controller_0"] = { types = { "create_radar:auto_yaw_controller" }, api = t.autoYaw },
        ["create_radar:auto_pitch_controller_0"] = { types = { "create_radar:auto_pitch_controller" }, api = t.autoPitch },
    }

    local origPeripheral = _G.peripheral
    _G.peripheral = {
        getNames = function()
            local out = {}
            for name in pairs(mockDevices) do
                table.insert(out, name)
            end
            return out
        end,
        getType = function(name)
            local d = mockDevices[name]
            if not d then return nil end
            return table.unpack(d.types)
        end,
        getMethods = function(name)
            local d = mockDevices[name]
            if not d then return nil end
            local methods = {}
            for k, v in pairs(d.api) do
                if type(v) == "function" and not k:match("^_") then
                    table.insert(methods, k)
                end
            end
            return methods
        end,
        wrap = function(name)
            local d = mockDevices[name]
            return d and d.api or nil
        end,
    }

    local probePath = fs.exists("tools/probe.lua") and "tools/probe.lua" or "/repo/tools/probe.lua"
    local ok, err = pcall(dofile, probePath)
    _G.peripheral = origPeripheral
    assertTrue(ok, "tools/probe.lua failed: " .. tostring(err))
    assertTrue(fs.exists("probe_dump.json"), "probe_dump.json was not created")

    fs.delete("probe_dump.json")
    print("=== Probe Smoke Test PASSED ===")
end

runScenarioTest()
runProbeSmokeTest()

print("")
require("sim.test_stage1")
print("")
require("sim.test_stage2")
print("")
require("sim.test_stage3")
print("")
require("sim.test_stage4")
print("")
require("sim.test_stage5")

print("\nALL LOCAL CHECKS PASSED!")
