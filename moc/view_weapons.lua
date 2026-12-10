-- moc/view_weapons.lua
-- Military C2 Weapons & Fire Control Console (Left/Right Split):
--   Left Panel:  All guns grouped by `groupId` with state badges, visual ammo bars & hold reasons.
--   Right Panel: Scoped Fire Control (ALL / Group / Turret) with telemetry, MASTER ARM/SAFE,
--                ROE selector (SAFE / PLAYERS / ALL HOSTILE), and full-width red !! E-STOP ALL !!.

local Protocol = require("common.protocol")
local UI = require("moc.ui_util")
local P = UI.PALETTE

local M = {}

local function stateBadge(t)
    if not t.online then return "[OFFL]", P.hostile end
    if t.state == Protocol.TURRET_STATE.FIRING then return "[FIRE]", P.hostile end
    if t.state == Protocol.TURRET_STATE.KILL_SWITCH then return "[KILL]", P.hostile end
    if t.state == Protocol.TURRET_STATE.EMPTY then return "[EMPT]", P.hostile end
    if t.state == Protocol.TURRET_STATE.LOW_AMMO then return "[LOW!]", P.caution end
    if t.state == Protocol.TURRET_STATE.HOLD_FIRE then return "[HOLD]", P.caution end
    if t.state == Protocol.TURRET_STATE.IDLE then return "[IDLE]", P.accent end
    return "[SAFE]", P.muted
end

function M.render(win, hitboxes, state, tsMs)
    hitboxes:clear()
    local w, h = win.getSize()
    UI.fillRect(win, 1, 1, w, h, P.bg)

    UI.drawHeader(win, "MOC // WEAPONS & FIRE CONTROL", state:getThreatLevel(tsMs), nil)

    local midX = math.max(24, math.floor(w * 0.54))
    UI.drawVLine(win, midX, 2, h, "|", P.border, P.bg)

    -- =========================================================================
    -- LEFT PANEL: Grouped Guns & Ammo Roster
    -- =========================================================================
    local lw = midX - 2
    local y = 2
    local allSel = (state.weaponsScopeType == "ALL")
    UI.drawButton(win, hitboxes, 2, y, "[ ALL GROUPS ]", "WEAPONS_SCOPE",
        { scopeType = "ALL", scopeId = nil },
        allSel and P.btnActiveFg or P.btnFg, allSel and P.btnActiveBg or P.btnBg)
    y = y + 2

    local groups = state:getGroups()
    local allTurrets = state:getTurrets(nil, tsMs)

    if #allTurrets == 0 then
        UI.writeAt(win, 2, y, "(no turrets reporting)", P.muted, P.bg)
    else
        for _, gid in ipairs(groups) do
            local gTurrets = state:getTurrets(gid, tsMs)
            if #gTurrets > 0 and y <= h - 1 then
                local gSel = (state.weaponsScopeType == "GROUP" and state.weaponsScopeId == gid)
                local gBg = gSel and P.accent or colors.gray
                local gFg = gSel and colors.black or colors.white
                UI.fillRect(win, 1, y, midX - 1, y, gBg)
                UI.writeAt(win, 2, y, UI.fit(string.format("GRP: %s (%d)", gid, #gTurrets), lw), gFg, gBg)
                hitboxes:add(1, y, midX - 1, y, "WEAPONS_SCOPE", { scopeType = "GROUP", scopeId = gid })
                y = y + 1

                for _, t in ipairs(gTurrets) do
                    if y > h - 1 then break end
                    local tSel = (state.weaponsScopeType == "TURRET" and state.weaponsScopeId == t.turretId)
                    local tBg = tSel and colors.gray or P.bg
                    local badge, bCol = stateBadge(t)
                    local bar = UI.ammoBar(t.ammoCount, t.ammoMax, 6)
                    local ammoTxt = string.format("%3d/%-3d", t.ammoCount or 0, t.ammoMax or 128)

                    UI.fillRect(win, 1, y, midX - 1, y, tBg)
                    UI.writeAt(win, 2, y, badge, bCol, tBg)
                    UI.writeAt(win, 9, y, UI.fit(t.label or t.turretId, math.max(6, lw - 22)), P.text, tBg)
                    if lw >= 28 then
                        UI.writeAt(win, midX - 16, y, bar .. " " .. ammoTxt,
                            (t.ammoCount or 0) <= 16 and P.caution or P.accent, tBg)
                    end
                    hitboxes:add(1, y, midX - 1, y, "WEAPONS_SCOPE", { scopeType = "TURRET", scopeId = t.turretId })
                    y = y + 1
                end
                y = y + 1
            end
        end
    end

    -- =========================================================================
    -- RIGHT PANEL: Fire Control & Command Panel
    -- =========================================================================
    local rx = midX + 2
    local rw = w - rx
    if rw < 14 then return end

    local ry = 2
    local scopeTitle = "SCOPE: ALL GROUPS"
    local cmdGroupId = nil
    local cmdTargetId = nil
    local selectedTurret = nil

    if state.weaponsScopeType == "GROUP" then
        scopeTitle = "SCOPE: GRP " .. tostring(state.weaponsScopeId)
        cmdGroupId = state.weaponsScopeId
    elseif state.weaponsScopeType == "TURRET" then
        selectedTurret = state.turrets[state.weaponsScopeId]
        scopeTitle = "SCOPE: " .. tostring(selectedTurret and selectedTurret.label or state.weaponsScopeId)
        cmdGroupId = selectedTurret and selectedTurret.groupId or nil
        cmdTargetId = state.weaponsScopeId
    end

    UI.writeAt(win, rx, ry, UI.fit(scopeTitle, rw), colors.black, P.accent); ry = ry + 2

    -- Telemetry summary for selected turret or group
    if selectedTurret then
        local online = state.turretWatchdog:isAlive(selectedTurret.turretId, tsMs)
        UI.writeAt(win, rx, ry, UI.fit("STATE: " .. (online and tostring(selectedTurret.state) or "OFFLINE"), rw),
            online and P.text or P.hostile, P.bg); ry = ry + 1
        UI.writeAt(win, rx, ry, UI.fit("ROE: " .. tostring(selectedTurret.roe)
            .. " | ARM: " .. (selectedTurret.armed and "YES" or "NO"), rw), P.text, P.bg); ry = ry + 1
        if selectedTurret.pos then
            UI.writeAt(win, rx, ry, UI.fit(string.format("POS: %.0f, %.0f, %.0f",
                selectedTurret.pos.x, selectedTurret.pos.y, selectedTurret.pos.z), rw), P.muted, P.bg); ry = ry + 1
        end
        UI.writeAt(win, rx, ry, UI.fit(string.format("YAW:%.0f PITCH:%.0f",
            selectedTurret.yaw or 0, selectedTurret.pitch or 0), rw), P.muted, P.bg); ry = ry + 1
        UI.writeAt(win, rx, ry, UI.fit(string.format("AMMO: %d/%d",
            selectedTurret.ammoCount or 0, selectedTurret.ammoMax or 128), rw), P.accent, P.bg); ry = ry + 1
        if selectedTurret.holdReason then
            UI.writeAt(win, rx, ry, UI.fit("HOLD: " .. tostring(selectedTurret.holdReason), rw), P.caution, P.bg); ry = ry + 1
        end
    else
        local scoped = (state.weaponsScopeType == "GROUP") and state:getTurrets(cmdGroupId, tsMs) or allTurrets
        local onlineN, armedN, totalAmmo = 0, 0, 0
        for _, t in ipairs(scoped) do
            if t.online then onlineN = onlineN + 1 end
            if t.armed then armedN = armedN + 1 end
            totalAmmo = totalAmmo + (t.ammoCount or 0)
        end
        UI.writeAt(win, rx, ry, UI.fit(string.format("ONLINE: %d / %d", onlineN, #scoped), rw), P.accent, P.bg); ry = ry + 1
        UI.writeAt(win, rx, ry, UI.fit(string.format("ARMED:  %d / %d", armedN, #scoped), rw),
            armedN > 0 and P.hostile or P.muted, P.bg); ry = ry + 1
        UI.writeAt(win, rx, ry, UI.fit(string.format("TOTAL AMMO: %d", totalAmmo), rw), P.text, P.bg); ry = ry + 1
    end

    ry = ry + 1
    -- Master Arm / Master Safe buttons
    if ry <= h - 6 then
        UI.writeAt(win, rx, ry, "FIRE AUTHORIZATION:", P.muted, P.bg); ry = ry + 1
        local bx = UI.drawButton(win, hitboxes, rx, ry, "[ MASTER ARM ]", "CMD_ARM",
            { armed = true, groupId = cmdGroupId, targetId = cmdTargetId }, P.btnDangerFg, P.btnDangerBg) + 1
        if bx + 13 <= w then
            UI.drawButton(win, hitboxes, bx, ry, "[ MASTER SAFE ]", "CMD_ARM",
                { armed = false, groupId = cmdGroupId, targetId = cmdTargetId }, P.btnSafeFg, P.btnSafeBg)
        else
            ry = ry + 1
            UI.drawButton(win, hitboxes, rx, ry, "[ MASTER SAFE ]", "CMD_ARM",
                { armed = false, groupId = cmdGroupId, targetId = cmdTargetId }, P.btnSafeFg, P.btnSafeBg)
        end
        ry = ry + 2
    end

    -- ROE Selector buttons
    if ry <= h - 4 then
        UI.writeAt(win, rx, ry, "RULES OF ENGAGEMENT:", P.muted, P.bg); ry = ry + 1
        local bx = rx
        bx = UI.drawButton(win, hitboxes, bx, ry, "[SAFE]", "CMD_ROE",
            { roe = Protocol.ROE_MODE.SAFE, groupId = cmdGroupId, targetId = cmdTargetId }, P.btnFg, P.btnBg) + 1
        bx = UI.drawButton(win, hitboxes, bx, ry, "[PLAYERS]", "CMD_ROE",
            { roe = Protocol.ROE_MODE.AUTO_PLAYERS, groupId = cmdGroupId, targetId = cmdTargetId }, colors.black, colors.yellow) + 1
        if bx + 7 <= w then
            UI.drawButton(win, hitboxes, bx, ry, "[ALL]", "CMD_ROE",
                { roe = Protocol.ROE_MODE.AUTO_ALL, groupId = cmdGroupId, targetId = cmdTargetId }, P.btnDangerFg, colors.orange)
        else
            ry = ry + 1
            UI.drawButton(win, hitboxes, rx, ry, "[ALL HOSTILE]", "CMD_ROE",
                { roe = Protocol.ROE_MODE.AUTO_ALL, groupId = cmdGroupId, targetId = cmdTargetId }, P.btnDangerFg, colors.orange)
        end
    end

    -- Bottom Full-Width Lockdown & Emergency Stop Buttons
    local estopY = h - 1
    if estopY > ry + 2 then
        local lockY = estopY - 2
        local lOn = state.lockdownActive == true
        local lLabel = UI.fit(lOn and "  [ LOCKDOWN: ENGAGED ]  " or "   [ LOCKDOWN: CLEAR ]   ", rw)
        UI.drawButton(win, hitboxes, rx, lockY, lLabel, "TOGGLE_LOCKDOWN", {},
            lOn and colors.white or colors.black, lOn and colors.magenta or colors.yellow)
    end
    if estopY > ry then
        local label = UI.fit("   !! EMERGENCY STOP ALL !!   ", rw)
        UI.fillRect(win, rx, estopY, w - 1, estopY, P.btnDangerBg)
        UI.writeAt(win, rx, estopY, label, P.btnDangerFg, P.btnDangerBg)
        hitboxes:add(rx, estopY, w - 1, estopY, "CMD_ESTOP", {})
    end
end

return M
