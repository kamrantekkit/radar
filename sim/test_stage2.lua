-- sim/test_stage2.lua
-- Integration tests for Stage 2 radar/ ingest pipeline (EntryStore + Tracker) in CraftOS-PC.

if package and fs and fs.exists("/repo/radar/tracker.lua") then
    package.path = "/repo/?.lua;/repo/?/init.lua;" .. package.path
end

local Protocol = require("common.protocol")
local World = require("sim.world")
local MockRadar = require("sim.mock_radar")
local MockPlayerDetector = require("sim.mock_player_detector")
local EntryStore = require("radar.entry_store")
local Tracker = require("radar.tracker")

local function assertTrue(cond, msg)
    if not cond then
        error("STAGE 2 ASSERTION FAILED: " .. tostring(msg), 2)
    end
end

local function runStage2Tests()
    print("=== Running Stage 2 (radar/) Integration Tests ===")
    local historyPath = "tmp_stage2_entry_history.json"
    if fs.exists(historyPath) then fs.delete(historyPath) end

    local world = World.createDefaultScenario()
    local monitor = MockRadar.new(world)
    local detector = MockPlayerDetector.new(world)

    local store = EntryStore.new({ path = historyPath, maxEntries = 50 })
    local tracker = Tracker.new({
        groupId = "main_base",
        radarId = "radar_main",
        radarLabel = "Main Ground Radar",
        radarType = "GROUND",
        radarPos = world.radarPos,
        maxRange = world.maxRange,
        edgeBuffer = 15,
        lostGraceMs = 4000,
        ignoreCategories = { ITEM = true },
        trusted = { "kamrantekkit" },
        knownPortals = world.knownPortals,
    }, store)

    local entryCountsByTrack = {}
    local entryClassByName = {}
    local portalByName = {}
    local lastTracks = {}
    local banditWalkFirstEntryId = nil

    -- Simulate 7.5 seconds at 0.5s steps (16 frames)
    for step = 0, 15 do
        local nowMs = 100000 + step * 500

        -- Build UUID -> player info map from mock player_detector
        local playerByUuid = {}
        for _, pname in ipairs(detector.getPlayersInRange(200)) do
            local pinfo = detector.getPlayerPos(pname)
            if pinfo and pinfo.uuid then
                playerByUuid[pinfo.uuid] = pinfo
            end
        end

        local tracks, newEntries = tracker:processPoll(monitor.getTracks(), playerByUuid, nowMs)
        lastTracks = tracks

        -- Ensure ITEM clutter never leaks through
        for _, tr in ipairs(tracks) do
            assertTrue(tr.category ~= "ITEM", "ITEM category must be filtered out")
        end

        for _, e in ipairs(newEntries) do
            entryCountsByTrack[e.trackId] = (entryCountsByTrack[e.trackId] or 0) + 1
            entryClassByName[e.name] = e.entryClass
            if e.portalName then
                portalByName[e.name] = e.portalName
            end
            if e.name == "Bandit_Walk" then
                banditWalkFirstEntryId = e.entryId
            end
        end

        world:step(0.5)
    end

    -- 1. Verify entry-point classifications
    assertTrue(entryClassByName["Bandit_Walk"] == Protocol.ENTRY_CLASS.PERIMETER,
        "Bandit_Walk should be PERIMETER, got " .. tostring(entryClassByName["Bandit_Walk"]))
    assertTrue(entryClassByName["Bandit_TP"] == Protocol.ENTRY_CLASS.TELEPORT,
        "Bandit_TP should be TELEPORT, got " .. tostring(entryClassByName["Bandit_TP"]))
    assertTrue(entryClassByName["Alex_Portal"] == Protocol.ENTRY_CLASS.PORTAL,
        "Alex_Portal should be PORTAL, got " .. tostring(entryClassByName["Alex_Portal"]))
    assertTrue(portalByName["Alex_Portal"] == "Nether Portal",
        "Alex_Portal portalName should be 'Nether Portal'")

    -- 2. Verify sweep dropout hysteresis (Bandit_Walk dropped out at t=3.0..3.5s -> must only have 1 entry!)
    assertTrue(entryCountsByTrack["11111111-2222-4333-8444-555555555501"] == 1,
        "Bandit_Walk should only emit 1 entry despite 0.5s dropout, got " ..
        tostring(entryCountsByTrack["11111111-2222-4333-8444-555555555501"]))

    -- 3. Verify exact UUID player fusion, trust status, live HP, and hostile-first sorting
    local byName = {}
    for _, tr in ipairs(lastTracks) do
        byName[tr.name] = tr
    end
    assertTrue(byName["kamrantekkit"] and byName["kamrantekkit"].trusted == true,
        "kamrantekkit must be trusted")
    assertTrue(byName["kamrantekkit"].health == 20, "kamrantekkit health should be 20")
    assertTrue(byName["Bandit_Walk"] and byName["Bandit_Walk"].trusted == false,
        "Bandit_Walk must be untrusted")
    assertTrue(byName["Bandit_Walk"].health == 18, "Bandit_Walk health should be 18")
    assertTrue(byName["Bandit_Walk"].entryId == banditWalkFirstEntryId,
        "Bandit_Walk should retain its original entryId after dropout")
    assertTrue(lastTracks[1].category == "PLAYER" and not lastTracks[1].trusted,
        "Untrusted players should be sorted first")

    -- 4. Verify live whitelist update (addTrusted / removeTrusted)
    tracker:addTrusted("Bandit_Walk")
    assertTrue(tracker:isTrusted("bandit_walk"), "addTrusted should be case-insensitive")
    tracker:removeTrusted("BANDIT_WALK")
    assertTrue(not tracker:isTrusted("Bandit_Walk"), "removeTrusted should remove player")

    -- 5. Verify persistent entry_history.json across simulated reboot + dismiss/clear
    local reloadedStore = EntryStore.new({ path = historyPath, maxEntries = 50 })
    local all = reloadedStore:getAll()
    assertTrue(#all == 5, "Expected 5 persisted entries (4 players + 1 phantom), got " .. tostring(#all))
    local dismissed = reloadedStore:dismiss(banditWalkFirstEntryId)
    assertTrue(dismissed, "dismiss(entryId) should return true")
    assertTrue(#reloadedStore:getAll() == 4, "Entry count should drop to 4 after dismiss")
    reloadedStore:clear()
    assertTrue(#reloadedStore:getAll() == 0, "Entry count should be 0 after clear")

    fs.delete(historyPath)
    print("  Entry classification, hysteresis, UUID fusion, HP, whitelist, and persistence: OK")
    print("=== ALL STAGE 2 INTEGRATION TESTS PASSED! ===")
end

runStage2Tests()
