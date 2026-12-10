-- sim/test_stage4.lua
-- Integration & rendering tests for Stage 4 moc/ (state fusion, HANDOFF suppression,
-- split-pane/expand camera, auto-jump, and double-buffered Radar/Contacts/Weapons UIs).

if package and fs and fs.exists("/repo/moc/state.lua") then
    package.path = "/repo/?.lua;/repo/?/init.lua;" .. package.path
end

local Protocol = require("common.protocol")
local MocState = require("moc.state")
local UI = require("moc.ui_util")
local ViewRadar = require("moc.view_radar")
local ViewContacts = require("moc.view_contacts")
local ViewWeapons = require("moc.view_weapons")

local function assertTrue(cond, msg)
    if not cond then
        error("STAGE 4 ASSERTION FAILED: " .. tostring(msg), 2)
    end
end

--- Minimal headless terminal/monitor surface compatible with CC window.create().
local function makeMockSurface(w, h)
    local cx, cy = 1, 1
    local fg, bg = colors.white, colors.black
    local dev = {}
    function dev.getSize() return w, h end
    function dev.setCursorPos(x, y) cx, cy = x, y end
    function dev.getCursorPos() return cx, cy end
    function dev.setTextColor(c) fg = c end
    function dev.getTextColor() return fg end
    function dev.setTextColour(c) fg = c end
    function dev.getTextColour() return fg end
    function dev.setBackgroundColor(c) bg = c end
    function dev.getBackgroundColor() return bg end
    function dev.setBackgroundColour(c) bg = c end
    function dev.getBackgroundColour() return bg end
    function dev.isColor() return true end
    function dev.isColour() return true end
    function dev.clear() end
    function dev.clearLine() end
    function dev.write(_) end
    function dev.blit(_, _, _) end
    function dev.scroll(_) end
    function dev.setCursorBlink(_) end
    function dev.getCursorBlink() return false end
    function dev.setPaletteColor(...) end
    function dev.setPaletteColour(...) end
    function dev.getPaletteColor(_) return 1, 1, 1 end
    function dev.getPaletteColour(_) return 1, 1, 1 end
    return dev
end

local function hasHitboxAction(hitboxes, actionName)
    for _, h in ipairs(hitboxes.list) do
        if h.action == actionName then
            return true, h
        end
    end
    return false, nil
end

local function testMocStateAndFusion()
    print("  [1/2] Testing moc/state.lua (fusion, HANDOFF, auto-jump, split/expand) ...")
    local histPath = "tmp_stage4_moc_history.json"
    if fs.exists(histPath) then fs.delete(histPath) end

    local state = MocState.new({
        historyPath = histPath,
        autoJump = false,
        radarTimeoutMs = 4000,
        turretTimeoutMs = 4000,
    })

    local t0 = 50000
    -- Main Base: Ground Radar + Sky Radar seeing overlapping UUID
    state:ingestRadarFrame({
        radarId = "radar_main",
        radarLabel = "Main Ground",
        radarType = "GROUND",
        groupId = "main_base",
        radarPos = { x = 0, y = 64, z = 0 },
        maxRange = 150,
        tracks = {
            {
                id = "u-trusted", name = "kamrantekkit", category = "PLAYER", trusted = true,
                pos = { x = 10, y = 64, z = 5 }, dist = 11, health = 20, maxHealth = 20,
                entryClass = "PERIMETER", firstSeenPos = { x = 140, y = 64, z = 5 }, scannedTime = 100,
            },
            {
                id = "u-walk", name = "Bandit_Walk", category = "PLAYER", trusted = false,
                pos = { x = 40, y = 64, z = -20 }, dist = 45, health = 18, maxHealth = 20,
                entryClass = "PERIMETER", firstSeenPos = { x = 145, y = 64, z = -20 }, scannedTime = 100,
            },
        },
    }, t0)

    state:ingestRadarFrame({
        radarId = "radar_sky",
        radarLabel = "Main Sky",
        radarType = "SKY",
        groupId = "main_base",
        radarPos = { x = 0, y = 90, z = 0 },
        maxRange = 180,
        tracks = {
            {
                id = "u-walk", name = "Bandit_Walk", category = "PLAYER", trusted = false,
                pos = { x = 41, y = 64, z = -20 }, dist = 46, scannedTime = 105,
            },
        },
    }, t0)

    -- Distant Outpost North (2,000 blocks away!)
    state:ingestRadarFrame({
        radarId = "radar_outpost_n",
        radarLabel = "Outpost North",
        radarType = "OUTPOST",
        groupId = "outpost_north",
        radarPos = { x = 100, y = 64, z = -2000 },
        maxRange = 120,
        tracks = {
            {
                id = "u-outpost-tp", name = "Bandit_TP", category = "PLAYER", trusted = false,
                pos = { x = 120, y = 64, z = -2040 }, dist = 44, health = 20, maxHealth = 20,
                entryClass = "TELEPORT", firstSeenPos = { x = 120, y = 64, z = -2040 }, scannedTime = 105,
            },
        },
    }, t0)

    -- Verify UUID deduplication & seenBy across radar_main + radar_sky
    local mainFused = state:getFusedTracks("GROUP", "main_base", t0)
    assertTrue(#mainFused == 2, "Expected 2 deduplicated tracks in main_base, got " .. tostring(#mainFused))
    local walkTrack = state:findTrackById("u-walk", t0)
    assertTrue(walkTrack and #walkTrack.seenBy == 2, "u-walk should be seenBy 2 radars")
    assertTrue(walkTrack.pos.x == 41, "Fresher scannedTime (105) should win position")
    assertTrue(walkTrack.health == 18, "Player HP should be preserved across fusion")

    -- Verify cross-radar HANDOFF suppression (radar_sky reporting u-walk already tracked by radar_main)
    local handoffEntry, raisedAlert = state:ingestEntryEvent({
        entryId = "radar_sky_1",
        trackId = "u-walk",
        radarId = "radar_sky",
        groupId = "main_base",
        name = "Bandit_Walk",
        category = "PLAYER",
        pos = { x = 41, y = 64, z = -20 },
        entryClass = "TELEPORT",
        trusted = false,
    }, t0)
    assertTrue(handoffEntry.handoff == true and handoffEntry.entryClass == "HANDOFF",
        "Cross-radar overlap must be classified as HANDOFF")
    assertTrue(not raisedAlert, "HANDOFF must NOT raise a false teleport alert")

    -- Verify distant outpost TELEPORT alert respects autoJump=false, then autoJump=true
    local _, alerted = state:ingestEntryEvent({
        entryId = "outpost_1",
        trackId = "u-outpost-tp",
        radarId = "radar_outpost_n",
        groupId = "outpost_north",
        name = "Bandit_TP",
        category = "PLAYER",
        pos = { x = 120, y = 64, z = -2040 },
        entryClass = "TELEPORT",
        trusted = false,
    }, t0)
    assertTrue(alerted and state.activeAlert ~= nil, "Outpost TP should raise activeAlert")
    assertTrue(state.panes[1].centerZ == 0, "autoJump=false must NOT yank camera away from Main Base")

    state.autoJump = true
    state:ingestEntryEvent({
        entryId = "outpost_2",
        trackId = "u-outpost-tp-2",
        radarId = "radar_outpost_n",
        groupId = "outpost_north",
        name = "Sneaky_TP",
        category = "PLAYER",
        pos = { x = 130, y = 64, z = -2050 },
        entryClass = "TELEPORT",
        trusted = false,
    }, t0)
    assertTrue(state.panes[1].centerX == 130 and state.panes[1].centerZ == -2050,
        "autoJump=true must jump camera to teleport coordinates")

    -- Verify split-pane & expandPane
    state:toggleSplit()
    assertTrue(state.radarLayout == "split", "toggleSplit should enter split layout")
    assertTrue(state.panes[1].scopeId == "main_base" and state.panes[2].scopeId == "outpost_north",
        "Split panes should auto-assign distinct groups")
    state:expandPane(2)
    assertTrue(state.radarLayout == "single" and state.panes[1].scopeId == "outpost_north",
        "expandPane(2) should expand outpost_north to full screen")

    -- Verify turret status ingestion & reboot entry persistence
    state:ingestTurretStatus({
        turretId = "turret_n1", groupId = "main_base", label = "North Autocannon",
        pos = { x = 10, y = 72, z = -5 }, state = Protocol.TURRET_STATE.FIRING,
        roe = Protocol.ROE_MODE.AUTO_PLAYERS, armed = true, ammoCount = 80, ammoMax = 128,
    }, t0)
    state:ingestTurretStatus({
        turretId = "turret_op1", groupId = "outpost_north", label = "Outpost Gun",
        pos = { x = 105, y = 70, z = -2005 }, state = Protocol.TURRET_STATE.IDLE,
        roe = Protocol.ROE_MODE.SAFE, armed = false, ammoCount = 12, ammoMax = 128,
    }, t0)
    assertTrue(#state:getTurrets(nil, t0) == 2, "Expected 2 turrets")
    assertTrue(state:getThreatLevel(t0) == "RED", "Threat level should be RED with untrusted players")

    local reloaded = MocState.new({ historyPath = histPath })
    assertTrue(#reloaded.entries == 3, "Expected 3 persisted entries after MOC reboot")

    fs.delete(histPath)
    return state, t0
end

local function testAllThreeViews(state, tsMs)
    print("  [2/2] Testing double-buffered rendering & hitboxes (Radar, Contacts, Weapons) ...")

    -- 1. Ultra-Wide RADAR Screen (120x40) in Single + Split modes
    local radarDev = makeMockSurface(120, 40)
    local radarWin = window.create(radarDev, 1, 1, 120, 40, false)
    local radarHit = UI.Hitboxes.new()

    state.radarLayout = "single"
    state:setPaneScope(1, "GROUP", "main_base")
    state:selectTrack("u-walk", false)
    ViewRadar.render(radarWin, radarHit, state, tsMs)
    assertTrue(hasHitboxAction(radarHit, "SELECT_TRACK"), "Radar map must register clickable track blips")
    assertTrue(hasHitboxAction(radarHit, "TOGGLE_LOCK"), "Wide Radar inspector must render [LOCK TARGET]")
    assertTrue(hasHitboxAction(radarHit, "TOGGLE_SPLIT"), "Radar header must render [SPLIT] button")
    assertTrue(hasHitboxAction(radarHit, "PAN"), "Radar footer must render arrow pan buttons")

    state:toggleSplit()
    ViewRadar.render(radarWin, radarHit, state, tsMs)
    assertTrue(hasHitboxAction(radarHit, "EXPAND_PANE"), "Split radar must render [EXP] expand buttons")

    -- 2. CONTACTS & Stored Entry-Point Screen (60x30)
    local contactsDev = makeMockSurface(60, 30)
    local contactsWin = window.create(contactsDev, 1, 1, 60, 30, false)
    local contactsHit = UI.Hitboxes.new()
    ViewContacts.render(contactsWin, contactsHit, state, tsMs)
    assertTrue(hasHitboxAction(contactsHit, "CONTACT_JUMP"), "Contacts screen must register tap-to-jump rows")
    assertTrue(hasHitboxAction(contactsHit, "SELECT_ENTRY"), "Contacts screen must register stored entry rows")

    -- 3. WEAPONS & Fire Control Screen (70x30)
    local weaponsDev = makeMockSurface(70, 30)
    local weaponsWin = window.create(weaponsDev, 1, 1, 70, 30, false)
    local weaponsHit = UI.Hitboxes.new()
    ViewWeapons.render(weaponsWin, weaponsHit, state, tsMs)
    assertTrue(hasHitboxAction(weaponsHit, "WEAPONS_SCOPE"), "Weapons left panel must register group/turret selectors")
    assertTrue(hasHitboxAction(weaponsHit, "CMD_ARM"), "Weapons right panel must register MASTER ARM/SAFE")
    assertTrue(hasHitboxAction(weaponsHit, "CMD_ROE"), "Weapons right panel must register ROE buttons")
    assertTrue(hasHitboxAction(weaponsHit, "CMD_ESTOP"), "Weapons right panel must register !! E-STOP ALL !!")
end

print("=== Running Stage 4 (moc/) Tests ===")
local st, ts = testMocStateAndFusion()
testAllThreeViews(st, ts)
print("=== ALL STAGE 4 TESTS PASSED! ===")
