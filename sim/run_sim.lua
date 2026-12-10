-- sim/run_sim.lua
-- Stage 0 verification runner for CraftOS-PC (works interactively or --headless).
-- Tests:
--   1. Mock radar, player_detector, and turret + ammo peripherals across a 7s scenario.
--   2. tools/probe.lua running against the mocked peripheral bus.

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
    print("=== [1/2] Running Mock World & Peripherals Test ===")
    local world = World.createDefaultScenario()
    local radar = MockRadar.new(world)
    local detector = MockPlayerDetector.new(world)
    local turret, ammoBox = MockTurret.new({ initialAmmo = 64 })

    local seen = {}
    local sawDropout = false
    local sawTeleport = false
    local sawPerimeter = false

    for step = 0, 14 do
        local tracks = radar.getTracks()
        local activeIds = {}

        for _, tr in ipairs(tracks) do
            activeIds[tr.id] = true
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
                            break
                        end
                    end
                    if class == "TELEPORT" and world.time > 0 then
                        sawTeleport = true
                    end
                end
                seen[tr.id] = true
                print(string.format("  t=%.1fs NEW %-18s dist=%5.1f class=%s",
                    world.time, tr.id, d, class))
            end
        end

        if world.time >= 3.0 and world.time < 3.5 and not activeIds["uuid-bandit-walk"] then
            sawDropout = true
        end

        world:step(0.5)
    end

    local players = detector.getPlayersInRange(200)
    assertTrue(#players >= 3, "Expected >=3 players in range, got " .. tostring(#players))
    assertTrue(sawPerimeter, "Expected perimeter entry detection")
    assertTrue(sawTeleport, "Expected interior teleport detection")
    assertTrue(sawDropout, "Expected simulated radar dropout window")

    -- Test turret fire + ammo decrement
    turret.setYaw(45)
    turret.setPitch(12.5)
    local fired = turret.fire()
    assertTrue(fired, "Turret should fire with ammo available")
    local items = ammoBox.list()
    assertTrue(items[1] and items[1].count == 63, "Ammo count should decrement from 64 to 63")

    print(string.format("  Players detected: %s", table.concat(players, ", ")))
    print("  Turret fire & ammo decrement: OK (64 -> 63)")
    print("=== Scenario Test PASSED ===\n")
end

local function runProbeSmokeTest()
    print("=== [2/2] Running tools/probe.lua Smoke Test ===")
    local world = World.createDefaultScenario()
    world:step(5.0) -- Advance so multiple players & entities are active

    local radar = MockRadar.new(world)
    local detector = MockPlayerDetector.new(world)
    local turret, ammoBox = MockTurret.new({ initialAmmo = 64 })

    local mockDevices = {
        radar_bearing_0 = { types = { "radar_bearing" }, api = radar },
        player_detector_0 = { types = { "player_detector" }, api = detector },
        turret_0 = { types = { "auto_yaw_controller" }, api = turret },
        ["minecraft:chest_0"] = { types = { "minecraft:chest", "inventory" }, api = ammoBox },
    }

    -- Temporarily shim global peripheral API so tools/probe.lua probes our mocks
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

    -- Clean up temporary probe_dump.json generated by smoke test
    fs.delete("probe_dump.json")
    print("=== Probe Smoke Test PASSED ===")
end

runScenarioTest()
runProbeSmokeTest()
print("\nALL STAGE 0 LOCAL CHECKS PASSED!")
