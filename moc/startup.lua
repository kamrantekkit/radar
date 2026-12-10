-- moc/startup.lua
-- Stage 4: Main Operations Centre (MOC) Multi-Monitor Military C2 Console.
-- Features:
--   - First-boot (or `startup --setup`) interactive tap-to-assign multi-monitor wizard
--     for RADAR (ultra-wide), CONTACTS, and WEAPONS (falls back to tabs if <3 screens).
--   - Double-buffered window.create() rendering (zero flicker).
--   - Cross-screen linking: tapping a contact/entry on CONTACTS instantly jumps RADAR.
--   - Concurrent rednet listener, monitor_touch handler, and 5 Hz render loop.

local Protocol = require("common.protocol")
local Config = require("common.config")
local Net = require("common.net")
local MocState = require("moc.state")
local UI = require("moc.ui_util")
local ViewRadar = require("moc.view_radar")
local ViewContacts = require("moc.view_contacts")
local ViewWeapons = require("moc.view_weapons")
local ChatAlerts = require("moc.chat_alerts")
local Lockdown = require("moc.lockdown")

local CONFIG_PATH = "moc_config.json"

local DEFAULT_CONFIG = {
    netKey = "", -- optional local override (blank = use .net_secret.json)
    monitors = {
        radar = nil,
        contacts = nil,
        weapons = nil,
    },
    textScale = 0.5,
    refreshInterval = 0.2,
    autoJump = false,
    radarTimeoutMs = 4000,
    turretTimeoutMs = 4000,
    maxHistory = 200,
    -- Stage 5: Chat Box Toast alerts & $moc authorized players
    alertPlayers = { "kamrantekkit" },
    alertCooldownMs = 10000,
    chatPrefix = "MOC",
    -- Stage 5: Redstone Relay Base Lockdown
    lockdownRelay = "",
    lockdownUseRelay = true,
    sirenSide = "top",
    doorSide = "bottom",
    invertDoorSignal = false,
    autoLockdownOnTeleport = true,
}

local function findMonitors()
    local list = {}
    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.hasType(name, "monitor") then
            table.insert(list, name)
        end
    end
    table.sort(list)
    return list
end

--- Interactive monitor assignment wizard: lights up every attached monitor and
--- lets the user tap physical screens in-game to assign RADAR, CONTACTS, WEAPONS.
local function runMonitorWizard(cfg)
    local monitors = findMonitors()
    if #monitors == 0 then
        print("No monitors detected! Running on local computer terminal (tabbed mode).")
        cfg.monitors = { radar = nil, contacts = nil, weapons = nil }
        return cfg
    end

    local roles = {
        { key = "radar", title = "1/3: RADAR SCREEN (Largest / Ultra-Wide)" },
        { key = "contacts", title = "2/3: CONTACTS & ENTRY LOG SCREEN" },
        { key = "weapons", title = "3/3: WEAPONS & FIRE CONTROL SCREEN" },
    }

    local assigned = {}
    local used = {}

    for _, role in ipairs(roles) do
        -- Check if any unassigned monitors remain
        local remaining = 0
        for _, mName in ipairs(monitors) do
            if not used[mName] then remaining = remaining + 1 end
        end
        if remaining == 0 then
            break
        end

        -- Light up all monitors with clear tap prompt
        for _, mName in ipairs(monitors) do
            local m = peripheral.wrap(mName)
            if m then
                pcall(m.setTextScale, 1)
                m.setBackgroundColor(used[mName] and colors.gray or colors.blue)
                m.setTextColor(colors.white)
                m.clear()
                m.setCursorPos(2, 2)
                m.write("MONITOR: " .. mName)
                m.setCursorPos(2, 4)
                if used[mName] then
                    m.write("ASSIGNED -> " .. string.upper(used[mName]))
                else
                    m.write("TAP THIS SCREEN FOR:")
                    m.setCursorPos(2, 5)
                    m.setTextColor(colors.lime)
                    m.write(role.title)
                end
            end
        end

        term.clear()
        term.setCursorPos(1, 1)
        print("=== MOC MULTI-MONITOR SETUP WIZARD ===")
        print("Assigning: " .. role.title)
        print("Tap the physical monitor in-game, or press [S] to skip (use tabs).")

        while true do
            local ev, p1 = os.pullEvent()
            if ev == "monitor_touch" and not used[p1] then
                assigned[role.key] = p1
                used[p1] = role.key
                print("  -> Assigned " .. role.key .. " to " .. p1)
                break
            elseif ev == "char" and string.lower(p1) == "s" then
                print("  -> Skipped " .. role.key .. " (will use tab fallback)")
                break
            end
        end
    end

    cfg.monitors = {
        radar = assigned.radar,
        contacts = assigned.contacts,
        weapons = assigned.weapons,
    }
    Config.save(CONFIG_PATH, cfg)
    return cfg
end

--- Execute a UI hitbox action, updating MOC state and broadcasting MOC_CMD if needed.
local function handleAction(state, action, payload, sendCmd)
    payload = payload or {}

    if action == "SCOPE_ALL" then
        state.radarLayout = "single"
        state.activePane = 1
        state:setPaneScope(1, "ALL", nil)
    elseif action == "SCOPE_GROUP" then
        state:setPaneScope(state.activePane, "GROUP", payload.groupId)
    elseif action == "TOGGLE_SPLIT" then
        state:toggleSplit()
    elseif action == "EXPAND_PANE" then
        state:expandPane(payload.paneIdx or 1)
    elseif action == "SELECT_PANE" then
        state.activePane = payload.paneIdx or 1
    elseif action == "TOGGLE_AUTOJUMP" then
        state.autoJump = not state.autoJump
    elseif action == "TOGGLE_TRAILS" then
        state.showTrails = not state.showTrails
    elseif action == "TOGGLE_ITEMS" then
        state.showItems = not state.showItems
    elseif action == "PAN" then
        local pane = state.panes[state.activePane]
        local step = (pane and pane.blocksPerCell or 4.0) * 8
        state:pan((payload.dx or 0) * step, (payload.dz or 0) * step, state.activePane)
    elseif action == "ZOOM" then
        state:zoom(payload.factor or 1.0, state.activePane)
    elseif action == "CENTER_PANE" then
        local pane = state.panes[state.activePane]
        state:setPaneScope(state.activePane, pane.scopeMode, pane.scopeId)
    elseif action == "SELECT_TRACK" then
        state:selectTrack(payload.trackId, false)
    elseif action == "CONTACT_JUMP" then
        state:selectTrack(payload.trackId, true)
    elseif action == "SELECT_ENTRY" then
        state:selectEntry(payload.entryId)
    elseif action == "TOGGLE_FOLLOW" then
        if state.followTrackId == payload.trackId then
            state.followTrackId = nil
        else
            state.followTrackId = payload.trackId
            state:selectTrack(payload.trackId, true)
        end
    elseif action == "STOP_FOLLOW" then
        state.followTrackId = nil
    elseif action == "TOGGLE_LOCK" then
        if state.lockedTrackId == payload.trackId then
            state.lockedTrackId = nil
            sendCmd(Protocol.CMD.LOCK_TARGET, { trackId = nil }, nil, payload.groupId)
        else
            state.lockedTrackId = payload.trackId
            sendCmd(Protocol.CMD.LOCK_TARGET, { trackId = payload.trackId }, nil, payload.groupId)
        end
    elseif action == "JUMP_ALERT" and state.activeAlert then
        local a = state.activeAlert
        state:jumpTo(a.pos.x, a.pos.z, state.activePane)
        state.selectedEntryId = a.entryId
        state.activeAlert = nil
    elseif action == "CLEAR_ALERT" then
        state.activeAlert = nil
    elseif action == "SET_CONTACTS_MODE" then
        state.contactsMode = payload.mode or "BOTH"
    elseif action == "WEAPONS_SCOPE" then
        state.weaponsScopeType = payload.scopeType or "ALL"
        state.weaponsScopeId = payload.scopeId
    elseif action == "TRUST_ADD" and payload.name then
        sendCmd(Protocol.CMD.TRUST_ADD, { name = payload.name })
    elseif action == "TRUST_REMOVE" and payload.name then
        sendCmd(Protocol.CMD.TRUST_REMOVE, { name = payload.name })
    elseif action == "DISMISS_ENTRY" and payload.entryId then
        state:dismissEntry(payload.entryId)
        sendCmd(Protocol.CMD.DISMISS_ENTRY, { entryId = payload.entryId })
    elseif action == "CLEAR_ENTRIES" then
        state:clearEntries()
        sendCmd(Protocol.CMD.CLEAR_ENTRIES, {})
    elseif action == "CMD_ARM" then
        sendCmd(Protocol.CMD.MASTER_ARM, { armed = payload.armed == true }, payload.targetId, payload.groupId)
    elseif action == "CMD_ROE" then
        sendCmd(Protocol.CMD.SET_ROE, { roe = payload.roe }, payload.targetId, payload.groupId)
    elseif action == "CMD_ESTOP" then
        sendCmd(Protocol.CMD.EMERGENCY_STOP, {})
    elseif action == "TOGGLE_LOCKDOWN" and payload.setLockdown then
        payload.setLockdown(not state.lockdownActive, "MOC_UI")
    end
end

local function main(...)
    local args = { ... }
    local forceSetup = false
    for _, a in ipairs(args) do
        if a == "--setup" or a == "setup" then
            forceSetup = true
        end
    end

    local cfg, existed = Config.loadOrCreate(CONFIG_PATH, DEFAULT_CONFIG)
    local monitors = findMonitors()

    if forceSetup or (not existed and #monitors > 0) then
        cfg = runMonitorWizard(cfg)
    end

    local modems = Net.openAllModems()
    Net.configureSecret(cfg.netKey)
    local state = MocState.new({
        autoJump = cfg.autoJump,
        radarTimeoutMs = cfg.radarTimeoutMs,
        turretTimeoutMs = cfg.turretTimeoutMs,
        maxHistory = cfg.maxHistory,
    })
    local chatAlerts = ChatAlerts.new(cfg)
    local lockdown = Lockdown.new(cfg)
    state.lockdownActive = lockdown.active

    local function setLockdown(enabled, reason)
        lockdown:set(enabled, reason)
        state.lockdownActive = lockdown.active
    end

    local function getStatusText()
        local tsMs = os.epoch("utc")
        local radars = state:getRadars(nil, tsMs)
        local turrets = state:getTurrets(nil, tsMs)
        local onlineR, onlineT, totalAmmo = 0, 0, 0
        for _, r in ipairs(radars) do if r.online then onlineR = onlineR + 1 end end
        for _, t in ipairs(turrets) do
            if t.online then onlineT = onlineT + 1 end
            totalAmmo = totalAmmo + (t.ammoCount or 0)
        end
        return string.format("COND:%s | RDR:%d/%d | GUN:%d/%d | AMMO:%d | LOCKDN:%s",
            state:getThreatLevel(tsMs), onlineR, #radars, onlineT, #turrets,
            totalAmmo, state.lockdownActive and "ON" or "OFF")
    end

    local function sendCmd(cmd, cmdArgs, targetId, groupId)
        Net.broadcast(Protocol.makeMocCmd(cmd, cmdArgs, targetId, { groupId = groupId }))
    end

    -- Build double-buffered surfaces for each assigned monitor (or terminal fallback)
    local surfaces = {} -- key: monitorName (or "term") -> { dev, win, role, hitboxes, tabbed }
    local function attachSurface(monName, role)
        if not monName or not peripheral.isPresent(monName) then return false end
        local dev = peripheral.wrap(monName)
        if not dev then return false end
        pcall(dev.setTextScale, cfg.textScale or 0.5)
        local w, h = dev.getSize()
        surfaces[monName] = {
            dev = dev,
            win = window.create(dev, 1, 1, w, h, false),
            role = role,
            hitboxes = UI.Hitboxes.new(),
            tabbed = false,
        }
        return true
    end

    local hasRadar = attachSurface(cfg.monitors.radar, "radar")
    local hasContacts = attachSurface(cfg.monitors.contacts, "contacts")
    local hasWeapons = attachSurface(cfg.monitors.weapons, "weapons")

    -- If fewer than 3 monitors assigned, enable tab bar on the primary surface (or terminal)
    local primaryKey = (hasRadar and cfg.monitors.radar)
        or (hasContacts and cfg.monitors.contacts)
        or (hasWeapons and cfg.monitors.weapons)

    if not primaryKey then
        local w, h = term.getSize()
        surfaces["term"] = {
            dev = term.current(),
            win = window.create(term.current(), 1, 1, w, h, false),
            role = "radar",
            hitboxes = UI.Hitboxes.new(),
            tabbed = true,
        }
        primaryKey = "term"
    elseif not (hasRadar and hasContacts and hasWeapons) then
        surfaces[primaryKey].tabbed = true
    end

    -- Request historical stored entry points from all online radars on boot
    sendCmd(Protocol.CMD.REQUEST_HISTORY, { limit = 50 })

    local function renderSurface(s, tsMs)
        local w, h = s.dev.getSize()
        local ww, wh = s.win.getSize()
        if w ~= ww or h ~= wh then
            s.win.reposition(1, 1, w, h)
        end

        s.win.setVisible(false)
        if s.role == "radar" then
            ViewRadar.render(s.win, s.hitboxes, state, tsMs)
        elseif s.role == "contacts" then
            ViewContacts.render(s.win, s.hitboxes, state, tsMs)
        elseif s.role == "weapons" then
            ViewWeapons.render(s.win, s.hitboxes, state, tsMs)
        end

        -- Optional tab switcher overlay on row 1 right side if fewer than 3 monitors
        if s.tabbed and w >= 42 then
            local tx = math.floor(w / 2) - 10
            for _, r in ipairs({ "radar", "contacts", "weapons" }) do
                local active = (s.role == r)
                local lbl = "[" .. string.upper(r:sub(1, 3)) .. "]"
                tx = UI.drawButton(s.win, s.hitboxes, tx, 1, lbl, "SWITCH_TAB", { role = r },
                    active and UI.PALETTE.btnActiveFg or UI.PALETTE.btnFg,
                    active and UI.PALETTE.btnActiveBg or colors.black) + 1
            end
        end

        s.win.setVisible(true)
    end

    local function renderAll()
        local tsMs = os.epoch("utc")
        for _, s in pairs(surfaces) do
            pcall(renderSurface, s, tsMs)
        end
        if primaryKey ~= "term" then
            term.setCursorPos(1, 1)
            term.clear()
            print("=== MOC C2 RUNNING ===")
            print("Modems: " .. tostring(#modems))
            print("Radar Mon:    " .. tostring(cfg.monitors.radar or "(tab)"))
            print("Contacts Mon: " .. tostring(cfg.monitors.contacts or "(tab)"))
            print("Weapons Mon:  " .. tostring(cfg.monitors.weapons or "(tab)"))
            print("")
            print("Run 'startup --setup' to reassign monitors.")
        end
    end

    local function networkLoop()
        while true do
            local _, pkt = Net.receive(1)
            if pkt then
                local tsMs = os.epoch("utc")
                if pkt.type == Protocol.MSG.RADAR_FRAME then
                    state:ingestRadarFrame(pkt.data, tsMs)
                elseif pkt.type == Protocol.MSG.ENTRY_EVENT then
                    local entry, highPrio = state:ingestEntryEvent(pkt.data, tsMs)
                    if highPrio and entry then
                        chatAlerts:notifyIntrusion(entry, tsMs)
                        if lockdown:onEntryEvent(entry) then
                            state.lockdownActive = lockdown.active
                        end
                    end
                elseif pkt.type == Protocol.MSG.TURRET_STATUS then
                    state:ingestTurretStatus(pkt.data, tsMs)
                elseif pkt.type == Protocol.MSG.MOC_CMD then
                    local d = pkt.data
                    if d.cmd == Protocol.CMD.SET_LOCKDOWN then
                        setLockdown(d.args and d.args.enabled == true, "REMOTE")
                    end
                end
            end
        end
    end

    local function inputLoop()
        while true do
            local ev, p1, p2, p3 = os.pullEvent()
            if ev == "monitor_touch" then
                local s = surfaces[p1]
                if s then
                    local action, payload = s.hitboxes:hit(p2, p3)
                    if action == "SWITCH_TAB" and payload and payload.role then
                        s.role = payload.role
                    elseif action then
                        payload = payload or {}
                        payload.setLockdown = setLockdown
                        handleAction(state, action, payload, sendCmd)
                    end
                    renderAll()
                end
            elseif ev == "mouse_click" and surfaces["term"] then
                local s = surfaces["term"]
                local action, payload = s.hitboxes:hit(p2, p3)
                if action == "SWITCH_TAB" and payload and payload.role then
                    s.role = payload.role
                elseif action then
                    payload = payload or {}
                    payload.setLockdown = setLockdown
                    handleAction(state, action, payload, sendCmd)
                end
                renderAll()
            elseif ev == "chat" then
                -- Advanced Peripherals chat_box event: ev, username, message, uuid, isHidden
                local handled = chatAlerts:handleChatCommand(p1, p2, {
                    getStatusText = getStatusText,
                    sendCmd = sendCmd,
                    setLockdown = function(on) setLockdown(on, "CHAT:" .. tostring(p1)) end,
                })
                if handled then
                    renderAll()
                end
            end
        end
    end

    local function renderLoop()
        while true do
            renderAll()
            sleep(cfg.refreshInterval or 0.2)
        end
    end

    parallel.waitForAny(networkLoop, inputLoop, renderLoop)
end

main(...)
