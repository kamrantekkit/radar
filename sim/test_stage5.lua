-- sim/test_stage5.lua
-- Unit & UI tests for Stage 5 upgrades:
--   1. moc/chat_alerts.lua (Toast popups, cooldown, authorized $moc chat commands)
--   2. moc/lockdown.lua (redstone_relay sirens & inverted blast doors on TELEPORT)
--   3. pocket/ui.lua (26x20 handheld C2 remote rendering & hitboxes)

if package and fs and fs.exists("/repo/moc/chat_alerts.lua") then
    package.path = "/repo/?.lua;/repo/?/init.lua;" .. package.path
end

local Protocol = require("common.protocol")
local MocState = require("moc.state")
local UI = require("moc.ui_util")
local ChatAlerts = require("moc.chat_alerts")
local Lockdown = require("moc.lockdown")
local PocketUI = require("pocket.ui")

local function assertTrue(cond, msg)
    if not cond then
        error("STAGE 5 ASSERTION FAILED: " .. tostring(msg), 2)
    end
end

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

local function testChatAlerts()
    print("  [1/3] Testing moc/chat_alerts.lua (Toasts + $moc commands) ...")
    local toasts = {}
    local messages = {}
    local mockChatBox = {
        sendToastToPlayer = function(body, title, player)
            table.insert(toasts, { body = body, title = title, player = player })
        end,
        sendMessageToPlayer = function(msg, player)
            table.insert(messages, { msg = msg, player = player })
        end,
    }

    local ca = ChatAlerts.new({
        alertPlayers = { "kamrantekkit" },
        alertCooldownMs = 10000,
    }, mockChatBox)

    local tpEntry = {
        entryId = "e1", trackId = "u-tp", name = "Bandit_TP", groupId = "outpost_north",
        pos = { x = 120, y = 64, z = -2040 }, entryClass = Protocol.ENTRY_CLASS.TELEPORT,
        trusted = false, handoff = false,
    }

    -- 1. First alert fires Toast popup
    local sent1 = ca:notifyIntrusion(tpEntry, 50000)
    assertTrue(sent1 == 1 and #toasts == 1, "Expected 1 Toast popup on TELEPORT")
    assertTrue(toasts[1].title == "TELEPORT DETECTED!", "Toast title mismatch")

    -- 2. Cooldown suppresses spam within 10s
    local sent2 = ca:notifyIntrusion(tpEntry, 55000)
    assertTrue(sent2 == 0 and #toasts == 1, "Cooldown must suppress duplicate Toast")

    -- 3. Unauthorized player cannot run $moc commands
    local sentCmds = {}
    local lockdownState = false
    local cbs = {
        getStatusText = function() return "COND:RED | AMMO:80" end,
        sendCmd = function(cmd, args, targetId, groupId)
            table.insert(sentCmds, { cmd = cmd, args = args, targetId = targetId, groupId = groupId })
        end,
        setLockdown = function(on) lockdownState = on end,
    }

    local hBad, errBad = ca:handleChatCommand("Bandit_TP", "$moc estop", cbs)
    assertTrue(not hBad and errBad == "UNAUTHORIZED", "Unauthorized player must be rejected")
    assertTrue(#sentCmds == 0, "Unauthorized command must not broadcast anything")

    -- 4. Authorized $moc commands execute and reply
    local h1 = ca:handleChatCommand("kamrantekkit", "$moc status", cbs)
    assertTrue(h1 and #messages == 1, "$moc status should reply to player")

    local h2 = ca:handleChatCommand("kamrantekkit", "$moc safe main_base", cbs)
    assertTrue(h2 and sentCmds[1].cmd == Protocol.CMD.MASTER_ARM and sentCmds[1].args.armed == false
        and sentCmds[1].groupId == "main_base", "$moc safe main_base failed")

    local h3 = ca:handleChatCommand("kamrantekkit", "$moc trust FriendPlayer", cbs)
    assertTrue(h3 and ca:isAuthorized("FriendPlayer") and sentCmds[2].cmd == Protocol.CMD.TRUST_ADD,
        "$moc trust should authorize and broadcast TRUST_ADD")

    local h4 = ca:handleChatCommand("kamrantekkit", "$moc lockdown on", cbs)
    assertTrue(h4 and lockdownState == true, "$moc lockdown on must engage lockdown")
end

local function testLockdown()
    print("  [2/3] Testing moc/lockdown.lua (redstone_relay sirens & doors) ...")
    local outputs = {}
    local mockRelay = {
        setOutput = function(side, val) outputs[side] = val end,
    }

    local ld = Lockdown.new({
        sirenSide = "top",
        doorSide = "bottom",
        invertDoorSignal = true, -- active-low blast doors
        autoLockdownOnTeleport = true,
    }, mockRelay)

    -- Initial clear state: siren=false, inverted door=true (open)
    assertTrue(not ld.active and outputs.top == false and outputs.bottom == true,
        "Initial lockdown state should be clear with inverted door open")

    -- Auto-engage on untrusted TELEPORT
    local tripped = ld:onEntryEvent({
        name = "Bandit_TP", entryClass = "TELEPORT", trusted = false, handoff = false,
    })
    assertTrue(tripped and ld.active and outputs.top == true and outputs.bottom == false,
        "Untrusted TELEPORT must engage siren and close inverted blast door")

    -- Manual clear
    ld:set(false)
    assertTrue(not ld.active and outputs.top == false and outputs.bottom == true,
        "Clearing lockdown must turn siren off and reopen doors")
end

local function testPocketUI()
    print("  [3/3] Testing pocket/ui.lua (26x20 handheld C2 UI) ...")
    local state = MocState.new({ historyPath = "tmp_stage5_pocket.json" })
    state:ingestRadarFrame({
        radarId = "radar_main", groupId = "main_base",
        radarPos = { x = 0, y = 64, z = 0 }, maxRange = 150,
        tracks = {
            { id = "u1", name = "Bandit_TP", category = "PLAYER", trusted = false, dist = 30, entryClass = "TELEPORT", pos = { x = 30, y = 64, z = 0 } },
        },
    }, 60000)
    state:ingestEntryEvent({
        entryId = "p1", trackId = "u1", name = "Bandit_TP", groupId = "main_base",
        pos = { x = 30, y = 64, z = 0 }, entryClass = "TELEPORT", trusted = false,
    }, 60000)

    local dev = makeMockSurface(26, 20)
    local win = window.create(dev, 1, 1, 26, 20, false)
    local hit = UI.Hitboxes.new()
    PocketUI.render(win, hit, state, 60000)

    local found = {}
    for _, h in ipairs(hit.list) do found[h.action] = true end
    assertTrue(found["CMD_ARM"], "Pocket UI missing ARM/SAFE buttons")
    assertTrue(found["CMD_ROE"], "Pocket UI missing ROE buttons")
    assertTrue(found["TOGGLE_LOCKDOWN"], "Pocket UI missing LOCKDOWN button")
    assertTrue(found["PROMPT_TRUST"], "Pocket UI missing TRUST button")
    assertTrue(found["CMD_ESTOP"], "Pocket UI missing E-STOP button")

    if fs.exists("tmp_stage5_pocket.json") then fs.delete("tmp_stage5_pocket.json") end
end

print("=== Running Stage 5 (Upgrades) Tests ===")
testChatAlerts()
testLockdown()
testPocketUI()
print("=== ALL STAGE 5 TESTS PASSED! ===")
